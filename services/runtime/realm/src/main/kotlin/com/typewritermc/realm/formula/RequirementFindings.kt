package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.check.CheckedExpression
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.FieldRead
import com.typewritermc.formula.check.FunctionCall
import com.typewritermc.formula.check.FunctionReference
import com.typewritermc.formula.check.ResourceRead
import com.typewritermc.formula.check.readType
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.execution.Requirements
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.items
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What is wrong with the requirements of the variable [resource]: a rule that reads more than the value it judges, also
 * through a definition it calls, and a default its own rules refuse, which nothing could be cleared to. Read through
 * [EntryFindings], which asks only a variable that can declare requirements.
 */
internal data class RequirementFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val values = valuesOf(reads)
        val list = values.requirements(resource) ?: return emptyList()
        val stored = (values.value(list) as? Availability.Available)?.value?.unwrapNamed()
        val rules = (stored as? DataValue.ListValueWrapper)?.items.orEmpty()
        if (rules.isEmpty()) return emptyList()
        val sites = reads.read(FormulasOf(resource)).filter { it.at.path.isBelow(list.path) }
        val checked = sites.associateWith { reads.read(CheckFormula(it.at)) }
        val outside =
            checked.flatMap { (site, formula) ->
                readsBeyondContent(formula).map {
                    ContentFinding(
                        REQUIREMENT_READS,
                        "A requirement can only read `value` and `previous`, not $it.",
                        site.at,
                    )
                }
            }
        // A rule that cannot run has its finding where it is written.
        val broken =
            checked.any { (site, formula) ->
                formula == null || formula.problems.isNotEmpty() || constantFailures(formula, site.at).isNotEmpty()
            }
        if (outside.isNotEmpty() || broken) return outside
        return refusedDefault(checkNotNull(values.export(resource)), rules.map { list.item(it.id) })
    }

    context(reads: RealmReads)
    private fun refusedDefault(
        default: ValueLocation,
        rules: List<ValueLocation>,
    ): List<ContentFinding> {
        val value = evaluationOf(default) as? Evaluation.Value ?: return emptyList()
        val judged = Requirements(reads) { value.value }
        return rules.mapNotNull { rule ->
            val holds = judged.holds(rule)
            when {
                holds is Evaluation.Value && holds.value == false -> {
                    ContentFinding(DEFAULT_REFUSED, "The default does not meet a requirement: ${judged.message(rule)}", default)
                }

                else -> {
                    failureOf(holds)?.let { ContentFinding("formula_failed", it, rule) }
                }
            }
        }
    }
}

/**
 * What [formula] reads that can change while no content does, as a creator knows it. One that does not check has said what
 * is wrong with it already, which is often that same read.
 */
context(reads: RealmReads)
internal fun readsBeyondContent(formula: CheckedFormula?): Set<String> =
    FormulaSources(reads).also { sources -> formula?.takeIf { it.problems.isEmpty() }?.tree?.let(sources::collect) }.beyond

/** The places in the content that [formula] reads, also through a definition. */
context(reads: RealmReads)
internal fun contentReadBy(formula: CheckedFormula?): Set<ValueLocation> =
    FormulaSources(reads).also { sources -> formula?.tree?.let(sources::collect) }.content

/** Where formulas get what they read, found through every value they name. */
private class FormulaSources(
    private val reads: RealmReads,
) {
    /** What can change while no content does. */
    val beyond = linkedSetOf<String>()
    val content = linkedSetOf<ValueLocation>()
    private val values = valuesOf(reads)

    fun collect(expression: CheckedExpression) {
        when (expression) {
            is FunctionCall -> called(expression.function)
            is FunctionReference -> called(expression.function)
            is ResourceRead -> exported(expression.id.toSkir())
            is FieldRead -> field(expression)
            else -> Unit
        }
        expression.parts.forEach(::collect)
    }

    private fun called(function: FormulaFunction) {
        if (function.readsTime) beyond += CLOCK
        if (function.rolls) beyond += ROLL
        if (function.live != null) beyond += "the live value `${function.name}`"
    }

    /** What naming [resource] reads: its export. One that exports nothing gives a reference, which reads nothing. */
    private fun exported(resource: ResourceId) {
        if (values.writable(resource)) {
            beyond += "the variable `${SourceEvaluationEnvironment(reads).resourceName(resource.toResourceId())}`"
        } else {
            values.export(resource)?.let(::formulasAt)
        }
    }

    /**
     * What reading a field of a resource reads: its formula when the resource is named here. Which resource any other
     * reference points at is not known, so a field that may hold a formula could read anything.
     */
    private fun field(read: FieldRead) {
        val named = (read.target as? ResourceRead)?.id?.toSkir()?.takeIf { values.exportOf(it) == null }
        if (named != null) return formulasAt(ValueLocation.of(named).field(read.field))
        if (holdsVar(read.target.type.unwrapNullable(), read.field)) beyond += "`${read.field}` through a reference"
    }

    private fun formulasAt(place: ValueLocation) {
        if (!content.add(place)) return
        reads
            .read(FormulasOf(place.resource))
            .filter { !it.changes && it.at.path.isBelow(place.path) }
            .forEach { site -> reads.read(CheckFormula(site.at))?.tree?.let(::collect) }
    }

    /** Whether [type] is a reference to resources whose [field] can be computed. */
    private fun holdsVar(
        type: TypeUse,
        field: String,
    ): Boolean {
        val catalog = values.catalog
        val link = (catalog.resolve(type) as? Resolution.Ready)?.value?.schema?.representation as? ResolvedRepresentation.LinkWrapper
        val fields =
            when (val target = link?.value?.target) {
                is ResourceMatch.TypeWrapper -> {
                    (catalog.resolve(target.value.use) as? Resolution.Ready)?.value?.schema?.fields
                }

                is ResourceMatch.DefinitionWrapper -> {
                    (catalog.authoredTypeOf(TypeSelection.of(target.value)) as? Resolution.Ready)?.value?.knownFields
                }

                else -> {
                    null
                }
            }
        val declared = fields?.firstOrNull { it.key == field }?.type ?: return false
        return readType(declared) != declared
    }
}

private fun TypeUse.unwrapNullable(): TypeUse = if (this is TypeUse.NullableWrapper) value.value else this

private fun ValuePath.isBelow(prefix: ValuePath): Boolean =
    segments.size >= prefix.segments.size && segments.subList(0, prefix.segments.size) == prefix.segments

private const val CLOCK = "the clock"
private const val ROLL = "a random roll"
private const val REQUIREMENT_READS = "requirement_reads_more"
private const val DEFAULT_REFUSED = "default_refused"
