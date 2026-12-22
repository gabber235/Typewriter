package com.typewritermc.realm.formula

import com.typewritermc.authoring.MisfitCause
import com.typewritermc.authoring.ValueVisitor
import com.typewritermc.authoring.ValueWalk
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.discovery.runExtension
import com.typewritermc.formula.FormulaDefinition
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.eval.EvaluationEnvironment
import com.typewritermc.formula.values.FormulaValueVisitor
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.VALUE_REFUSED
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
 * Every complete stored value inside [resource] whose Kotlin type refuses it, such as a time range that ends before it
 * starts: one finding with the type's own words, at the innermost refused value. A value that holds a formula or
 * something not filled in yet has no Kotlin value to ask, and neither does the resource itself.
 */
internal data class RefusedValuesOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val authored = tracked()
        val record = authored.record(resource) ?: return emptyList()
        val catalog = authored.viewCatalog.checked
        val type = catalog.completeTypeOf(resource, record.configuration) ?: return emptyList()
        val visitor = RefusalVisitor(SourceEvaluationEnvironment(reads))
        ValueWalk(catalog, visitor).walkPayload(DataValue.RecordWrapper(record.payload), type, ValueLocation.of(resource))
        return visitor.refused
    }
}

/** Stands for a value with no Kotlin value to ask: unfinished, misfitting, computed or refused itself. */
private data object Unknown

private class RefusalVisitor(
    private val environment: EvaluationEnvironment,
) : ValueVisitor<Any?> {
    val refused = mutableListOf<ContentFinding>()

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
        value: DataValue,
        use: TypeUse,
        at: ValueLocation,
    ): Any = Unknown

    /** [value], or Unknown after its Kotlin type refused it. A type a creator made has no Kotlin type. */
    private fun asked(
        actual: TypeUse,
        value: Any,
        at: ValueLocation,
    ): Any {
        if (actual.named?.definition?.contentOwner() != null) return value
        val binding = environment.binding(actual)
        return runExtension({
            binding.fromValueAny(value, environment)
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
