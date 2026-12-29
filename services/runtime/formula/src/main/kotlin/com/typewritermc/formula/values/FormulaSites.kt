package com.typewritermc.formula.values

import com.typewritermc.authoring.MisfitCause
import com.typewritermc.authoring.Position
import com.typewritermc.authoring.ValueVisitor
import com.typewritermc.authoring.ValueWalk
import com.typewritermc.authoring.append
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.authoring.root
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.chain.FormulaPlace
import com.typewritermc.formula.chain.ownField
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.isEngine
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.field
import com.typewritermc.types.function
import com.typewritermc.types.named
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.FunctionTypeUse
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * One formula a resource stores. [expected] is the function type it is the body of, and [holder] is where the value it
 * gives sits: the Var that stores it, or the function typed field it is the body of. A [body] is the stored function
 * itself, so evaluating its holder gives a function without running it. [computedAtFunction] marks a `Var.Computed`
 * at a function typed Var, whose text would see no parameters, so it is reported and not checked.
 * [changes] marks one that gives changes, which run in a transaction and not as a value.
 */
data class FormulaSite(
    val at: ValueLocation,
    val formula: StoredFormula,
    val expected: FunctionTypeUse,
    val holder: ValueLocation,
    val body: Boolean,
    val computedAtFunction: Boolean = false,
    val changes: Boolean = false,
    val inherits: Boolean = false,
) {
    /**
     * What is given to it by name wherever it runs. An engine it declares is not among them: that only says that it runs on
     * one, which it asks for where it reads it, so nothing takes an engine along that the formula never reads.
     */
    val given: List<FunctionParameterUse> get() = expected.context.filterNot { it.isEngine }

    /** Where in its entry it sits. */
    val place: FormulaPlace get() = if (changes) FormulaPlace.Changes else FormulaPlace.Field(at.path.ownField)
}

/**
 * Every formula [record] stores on [owner], found by the one schema walk. A value under a type that is gone holds no
 * fields in the error type, so a formula inside it is not found until the type returns.
 */
fun AuthoringRecord.formulaSites(
    owner: ResourceId,
    catalog: CheckedCatalog,
): List<FormulaSite> {
    val type = catalog.completeTypeOf(owner, configuration) ?: return emptyList()
    val use = checkNotNull(type.use.named)
    val sites = mutableListOf<FormulaSite>()
    val visitor = FormulaSitesVisitor(sites)
    val walk = ValueWalk(catalog, visitor)
    visitor.walk = walk
    walk.walk(DataValue.named(use, DataValue.RecordWrapper(payload)), type.use, ValueLocation.of(owner))
    if (use.definition != ConfigurationSetDefinition.id) return sites
    return sites.map { site ->
        if (site.holder in visitor.contributions) site.withInherited() else site
    }
}

/**
 * The formulas a read of the value at [at] can run: the one that gives it, else each one a part of its plain value
 * holds. Of a plain Var read only along [projection], those its value holds elsewhere do not count.
 */
fun List<FormulaSite>.readAt(
    at: ValueLocation,
    projection: ValuePath = ValuePath.root,
): List<FormulaSite> {
    val projected = listOf(at.append(projection), at.field("value").append(projection)).map { it.path.segments }
    return filter { site ->
        val segments = site.holder.path.segments
        site.holder.resource == at.resource &&
            segments.startsWith(at.path.segments) &&
            (projection.segments.isEmpty() || projected.any { it.startsWith(segments) || segments.startsWith(it) })
    }
}

/**
 * What the formulas of these sites read of where they run, by name: each slot [keeps] takes, given what its formula
 * was found to use. All of them run in one context, so two that give one name different types cannot.
 */
context(reads: QueryReads<ValueSource>)
fun List<FormulaSite>.slots(
    defaultsOf: NamedTypeUse? = null,
    keeps: (slot: FunctionParameterUse, used: Set<String>) -> Boolean,
): List<FunctionParameterUse> {
    val slots =
        flatMap { site ->
            val needed = reads.read(CheckFormula(site.at, defaultsOf))?.reads
            val used = needed?.context.orEmpty()
            (site.given + needed?.undeclaredSlots.orEmpty()).filter { keeps(it, used) }
        }.distinct()
    val twice = slots.groupBy { it.name }.filterValues { it.size > 1 }.keys
    check(twice.isEmpty()) { "The formulas of one value read ${twice.joinToString()} as different types." }
    return slots
}

internal fun <T> List<T>.startsWith(prefix: List<T>): Boolean = size >= prefix.size && subList(0, prefix.size) == prefix

/** A continuation is supplied on demand. Ordinary declared context remains required even if unused. */
internal fun FormulaSite.inputs(used: Set<String>) = given.filterNot { inherits && it.name == "inherited" && it.name !in used }

private fun FormulaSite.withInherited(): FormulaSite {
    if ((expected.context + expected.parameters).any { it.name == "inherited" }) return this
    // A stored function closes over its context. Its caller supplies only the explicit parameters.
    val type = if (body) TypeUse.FunctionWrapper(expected.copy(context = emptyList())) else expected.result
    val slot = FunctionParameterUse(name = "inherited", type = type)
    return copy(expected = expected.copy(context = expected.context + slot), inherits = true)
}

/**
 * Collects formula locations: a Var or function typed position is where a formula may sit. A computed Var is checked
 * against the Var type its field declares now, so a changed alias or declaration rechecks it; a plain Var is walked
 * on into its value, whose parts may each hold a formula that reads the same context. A value that does not fit is FitOf's to report.
 */
private class FormulaSitesVisitor(
    private val sites: MutableList<FormulaSite>,
) : ValueVisitor<Unit> {
    val contributions = mutableSetOf<ValueLocation>()
    lateinit var walk: ValueWalk<Unit>

    override fun defers(use: TypeUse): Boolean = use.isVar() || use is TypeUse.FunctionWrapper

    override fun deferred(
        position: Position,
        use: TypeUse,
    ) {
        val at = position.at
        if (use is TypeUse.FunctionWrapper) {
            position.value.storedFormula()?.let {
                sites += FormulaSite(at, it, use.value.reading(position.enclosing.orEmpty()), holder = at, body = true)
            }
            return
        }
        val named = position.value as? DataValue.NamedWrapper ?: return
        val arguments = (use as TypeUse.NamedWrapper).value.arguments
        val held = arguments.firstOrNull() ?: return
        val reads = arguments.getOrNull(1)?.function
        val payload = named.value.payload as? DataValue.RecordWrapper ?: return
        when (named.value.actualType.definition) {
            VarComputedDefinition.id -> computed(payload, held, reads, at)
            VarValueDefinition.id -> plain(position, payload, held, reads, at)
        }
    }

    /** A Var.Computed: its formula, which reads the Var's context. */
    private fun computed(
        payload: DataValue.RecordWrapper,
        held: TypeUse,
        reads: FunctionTypeUse?,
        at: ValueLocation,
    ) {
        if (reads == null) return
        val formula = payload.field("formula")?.storedFormula() ?: return
        sites +=
            FormulaSite(
                at.field("formula"),
                formula,
                reads,
                holder = at,
                body = false,
                computedAtFunction = held is TypeUse.FunctionWrapper,
                changes = held.named?.definition == com.typewritermc.stored.ChangesDefinition.id,
            )
    }

    /** A Var.Value: a function body when the Var holds a function, else a value whose own formulas are walked. */
    private fun plain(
        position: Position,
        payload: DataValue.RecordWrapper,
        held: TypeUse,
        reads: FunctionTypeUse?,
        at: ValueLocation,
    ) {
        val inner = payload.field("value") ?: return
        if (held is TypeUse.FunctionWrapper) {
            inner.storedFormula()?.let {
                val expected = held.value.reading(reads?.context.orEmpty())
                sites += FormulaSite(at.field("value"), it, expected, holder = at, body = true)
            }
        } else {
            walk.walk(position.below(held, inner, at.field("value")))
        }
    }

    /** This function, whose body also reads the [enclosing] context of the Var around it. Its own names win. */
    private fun FunctionTypeUse.reading(enclosing: List<FunctionParameterUse>): FunctionTypeUse {
        val own = (context + parameters).mapTo(mutableSetOf()) { it.name }
        return copy(context = context + enclosing.filter { it.name !in own })
    }

    override fun problem(
        at: ValueLocation,
        code: String,
        cause: MisfitCause,
    ) = Unit

    override fun placeholder(at: ValueLocation) = Unit

    override fun unfinished(at: ValueLocation) = Unit

    override fun nullValue(at: ValueLocation) = Unit

    override fun scalar(
        value: DataValue,
        kind: ScalarKind,
        at: ValueLocation,
    ) = Unit

    override fun link(
        link: DataValue.LinkWrapper,
        at: ValueLocation,
    ) = Unit

    override fun sequence(
        kind: CollectionKind,
        items: List<Unit>,
        at: ValueLocation,
    ) = Unit

    override fun mapping(
        rows: List<Pair<Unit, Unit>>,
        at: ValueLocation,
    ) = Unit

    override fun record(
        actual: TypeUse,
        fields: Map<String, Unit>,
        at: ValueLocation,
    ) {
        if (actual.named?.definition == StandardTypes.Patch.id) {
            fields.keys.mapTo(contributions) { at.field(it) }
        }
    }

    override fun named(
        actual: TypeUse,
        payload: Unit,
        at: ValueLocation,
    ) = Unit
}
