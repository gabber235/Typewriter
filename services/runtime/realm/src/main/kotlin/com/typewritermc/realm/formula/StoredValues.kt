package com.typewritermc.realm.formula

import com.typewritermc.authoring.MisfitCause
import com.typewritermc.authoring.Position
import com.typewritermc.authoring.ValueVisitor
import com.typewritermc.authoring.ValueWalk
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.discovery.ReportedKeys
import com.typewritermc.discovery.runExtension
import com.typewritermc.formula.FormulaDefinition
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.eval.EvaluationEnvironment
import com.typewritermc.formula.values.FormulaValueVisitor
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.VALUE_REFUSED
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.named
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What the Kotlin types say about the values one resource stores. [refused] has one finding for each value its type
 * refuses, and [onServers] each value it accepts that game servers say something about.
 */
internal class StoredValues(
    val refused: List<ContentFinding>,
    val onServers: List<ServerValue>,
) {
    companion object {
        val NONE = StoredValues(emptyList(), emptyList())
    }
}

/**
 * Every complete stored value inside [resource], given to its Kotlin type. One that is refused, such as a time range
 * that ends before it starts, gives a finding with the type's own words, at the innermost refused value. A value that
 * holds a formula or something not filled in yet has no Kotlin value to ask, and neither does the resource itself.
 */
context(reads: RealmReads)
internal fun storedValues(resource: ResourceId): StoredValues {
    val authored = tracked()
    val record = authored.record(resource) ?: return StoredValues.NONE
    val catalog = authored.viewCatalog.checked
    val type = catalog.completeTypeOf(resource, record.configuration) ?: return StoredValues.NONE
    val visitor = StoredValueVisitor(SourceEvaluationEnvironment(reads), extensions.reported)
    ValueWalk(catalog, visitor).walkPayload(DataValue.RecordWrapper(record.payload), type, ValueLocation.of(resource))
    return StoredValues(visitor.refused, visitor.onServers)
}

/** Stands for a value with no Kotlin value to ask: unfinished, misfitting, computed or refused itself. */
private data object Unknown

private class StoredValueVisitor(
    private val environment: EvaluationEnvironment,
    private val reported: ReportedKeys,
) : ValueVisitor<Any?> {
    val refused = mutableListOf<ContentFinding>()
    val onServers = mutableListOf<ServerValue>()

    override fun problem(
        at: ValueLocation,
        code: String,
        cause: MisfitCause,
    ) = Unit

    override fun placeholder(at: ValueLocation): Any = Unknown

    override fun unfinished(at: ValueLocation): Any = Unknown

    override fun nullValue(at: ValueLocation): Any? = null

    override fun scalar(
        value: DataValue,
        kind: ScalarKind,
        at: ValueLocation,
    ): Any? = FormulaValueVisitor.scalar(value, kind, at)

    override fun link(
        link: DataValue.LinkWrapper,
        at: ValueLocation,
    ): Any = FormulaValueVisitor.link(link, at)

    override fun sequence(
        kind: CollectionKind,
        items: List<Any?>,
        at: ValueLocation,
    ): Any = if (Unknown in items) Unknown else FormulaValueVisitor.sequence(kind, items, at)

    override fun mapping(
        rows: List<Pair<Any?, Any?>>,
        at: ValueLocation,
    ): Any = if (rows.any { it.first == Unknown || it.second == Unknown }) Unknown else FormulaValueVisitor.mapping(rows, at)

    override fun record(
        actual: TypeUse,
        fields: Map<String, Any?>,
        at: ValueLocation,
    ): Any =
        when {
            at.path.segments.isEmpty() || actual.named?.definition in FORMULA_HOLDERS || Unknown in fields.values -> Unknown
            else -> asked(actual, FormulaValueVisitor.record(actual, fields, at), at)
        }

    override fun named(
        actual: TypeUse,
        payload: Any?,
        at: ValueLocation,
    ): Any = if (payload == Unknown) Unknown else asked(actual, FormulaValueVisitor.named(actual, payload, at), at)

    override fun defers(use: TypeUse): Boolean = use is TypeUse.FunctionWrapper

    override fun deferred(
        position: Position,
        use: TypeUse,
    ): Any = Unknown

    /** [value], or Unknown after its Kotlin type refused it. A type a creator made has no Kotlin type. */
    private fun asked(
        actual: TypeUse,
        value: Any,
        at: ValueLocation,
    ): Any {
        val definition = actual.named?.definition
        if (definition?.contentOwner() != null) return value
        val binding = environment.binding(actual)
        return runExtension({
            val native = binding.fromValueAny(value, environment)
            if (definition != null && native != null && reported.concerns(definition)) onServers += ServerValue(definition, native, at)
            value
        }) { failure ->
            refused += ContentFinding(VALUE_REFUSED, failure.message ?: "This value is not allowed here.", at)
            Unknown
        }
    }

    private companion object {
        val FORMULA_HOLDERS = setOf(VarValueDefinition.id, VarComputedDefinition.id, FormulaDefinition.id)
    }
}
