package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.edit.matches
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.events.KEPT_VALUE
import com.typewritermc.events.PREVIOUS_VALUE
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.check.CheckedExpression
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.EveryRow
import com.typewritermc.formula.check.FieldRead
import com.typewritermc.formula.check.FunctionCall
import com.typewritermc.formula.check.FunctionReference
import com.typewritermc.formula.check.LocalRead
import com.typewritermc.formula.check.ReadAs
import com.typewritermc.formula.check.ResourceRead
import com.typewritermc.formula.check.ThingRead
import com.typewritermc.formula.check.readType
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.evaluate
import com.typewritermc.formula.execution.Requirements
import com.typewritermc.formula.execution.startOf
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.types.Ref
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.items
import com.typewritermc.types.named
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What is wrong with the requirements of the variable [resource]: a rule that reads what can change by itself, also through
 * a definition it calls, one that a change of another variable can break, and a default its own rules refuse, which nothing
 * could be cleared to. Read through [EntryFindings], which asks only a variable that can declare requirements.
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
        val sources = checked.mapValues { (_, formula) -> sourcesOf(formula, resource) }
        val outside =
            sources.flatMap { (site, read) ->
                read.beyond.map { ContentFinding(REQUIREMENT_READS, "A requirement cannot read $it.", site.at) }
            }
        val conditions = rules.map { list.item(it.id).field(CONDITION) }
        val unguarded =
            sources
                .filterKeys { it.holder in conditions }
                .flatMap { (site, read) -> (read.variables - resource).mapNotNull { unguarded(site.at, it) } }
        // A rule that cannot run has its finding where it is written.
        val broken =
            checked.any { (site, formula) ->
                formula == null || formula.problems.isNotEmpty() || constantFailures(formula, site.at).isNotEmpty()
            }
        if (outside.isNotEmpty() || broken) return outside + unguarded
        val untried =
            checked
                .filter { (site, formula) ->
                    sources.getValue(site).variables.isNotEmpty() || formula?.needsKeys() == true
                }.keys
        val tried = rules.map { list.item(it.id) }.filter { rule -> untried.none { it.at.path.isBelow(rule.path) } }
        return unguarded + refusedDefault(checkNotNull(values.export(resource)), tried)
    }

    /**
     * That the rule at [rule] reads the variable [other], which can break it with nothing that checks it. Null once a rule
     * there reads this variable in turn.
     */
    context(reads: RealmReads)
    private fun unguarded(
        rule: ValueLocation,
        other: ResourceId,
    ): ContentFinding? {
        val there = valuesOf(reads).requirements(other)
        val guarded =
            there != null &&
                reads.read(FormulasOf(other)).any { site ->
                    site.at.path.isBelow(there.path) && resource in sourcesOf(reads.read(CheckFormula(site.at)), other).variables
                }
        if (guarded) return null
        val name = SourceEvaluationEnvironment(reads).resourceName(other.toResourceId())
        return ContentFinding(
            REQUIREMENT_UNGUARDED,
            "This is checked when this variable changes, not when `$name` does. Add a requirement to `$name` too.",
            rule,
            listOfNotNull(there),
            DiagnosticSeverity.WARNING,
        )
    }

    /** Whether this asks for a key of what it judges, which nothing has while its default is tried. */
    private fun CheckedFormula.needsKeys(): Boolean = (reads.context - setOf(KEPT_VALUE, PREVIOUS_VALUE)).isNotEmpty() || tree.readsKey()

    private fun CheckedExpression.readsKey(): Boolean = (this is ThingRead && isKey) || parts.any { it.readsKey() }

    context(reads: RealmReads)
    private fun refusedDefault(
        default: ValueLocation,
        rules: List<ValueLocation>,
    ): List<ContentFinding> {
        val value = startOf(resource) { evaluationOf(it) } as? Evaluation.Value ?: return emptyList()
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
internal fun readsBeyondContent(formula: CheckedFormula?): Set<String> {
    val sources = sourcesOf(formula)
    val environment = SourceEvaluationEnvironment(reads)
    return sources.beyond + sources.variables.map { "the variable `${environment.resourceName(it.toResourceId())}`" }
}

/** Whether [formula] reads something the game says, such as the weather, also through a definition. */
context(reads: RealmReads)
internal fun readsTheGame(formula: CheckedFormula?): Boolean = sourcesOf(formula).given.isNotEmpty()

/** Where [formula] gets what it reads. In a rule on [judged], the fields of the `value` it is given are no read of that. */
context(reads: RealmReads)
private fun sourcesOf(
    formula: CheckedFormula?,
    judged: ResourceId? = null,
): FormulaSources = FormulaSources(reads, judged).also { sources -> formula?.takeIf { it.problems.isEmpty() }?.tree?.let(sources::collect) }

/**
 * The places in the content that the formula at [at] reads, also through a definition, and through a reference to one of
 * [resources].
 */
context(reads: RealmReads)
internal fun contentReadBy(
    at: ValueLocation,
    resources: Map<ResourceId, AuthoringRecord>,
): Set<ValueLocation> {
    val sources = FormulaSources(reads)
    reads.read(CheckFormula(at))?.tree?.let(sources::collect)
    return sources.content + sources.referenced.flatMap { it.places(at, resources) }
}

/**
 * The field this reads through a reference: of the resource the reference points at, or of every one it could point at
 * when that depends on what the formula is given.
 */
context(reads: RealmReads)
private fun FieldRead.places(
    at: ValueLocation,
    resources: Map<ResourceId, AuthoringRecord>,
): List<ValueLocation> {
    val given = if (target.readsLocals()) null else with(SourceEvaluationEnvironment(reads)) { target.evaluate(emptyMap(), at) }
    if (given is Evaluation.Value) {
        return listOfNotNull((given.value as? Ref<*, *>)?.let { ValueLocation.of(it.target.toSkir()).field(field) })
    }
    val catalog = valuesOf(reads).catalog
    val accepted = catalog.linkTarget(target.type) ?: return emptyList()
    return resources.filterValues { it.matches(accepted, catalog) }.keys.map { ValueLocation.of(it).field(field) }
}

private fun CheckedExpression.readsLocals(): Boolean = this is LocalRead || parts.any { it.readsLocals() }

/** What a reference of [type] may point at, or null when [type] is no reference. */
private fun CheckedCatalog.linkTarget(type: TypeUse): ResourceMatch? =
    ((resolve(type.unwrapNullable()) as? Resolution.Ready)?.value?.schema?.representation as? ResolvedRepresentation.LinkWrapper)
        ?.value
        ?.target

/** Where formulas get what they read, found through every value they name. */
private class FormulaSources(
    private val reads: RealmReads,
    private val judged: ResourceId? = null,
) {
    /** What can change while no content does and nobody writes it. */
    val beyond = linkedSetOf<String>()

    /** The variables of which it reads what is stored. */
    val variables = linkedSetOf<ResourceId>()

    /** What it reads that the game says, which the realm cannot ask. */
    val given = linkedSetOf<ResourceId>()
    val content = linkedSetOf<ValueLocation>()

    /** The fields read through a reference, of a resource that is not named where it is read. */
    val referenced = linkedSetOf<FieldRead>()
    private val values = valuesOf(reads)

    fun collect(expression: CheckedExpression) = collect(expression, partly = false)

    /** With [partly], only a field of what [expression] gives is used. */
    private fun collect(
        expression: CheckedExpression,
        partly: Boolean,
    ) {
        when (expression) {
            is FunctionCall -> called(expression.function)
            is FunctionReference -> called(expression.function)
            is ResourceRead -> exported(expression.id.toSkir(), expression.asked)
            is FieldRead -> field(expression, partly)
            is ThingRead -> thing(expression)
            is EveryRow -> variables += expression.variable.toSkir()
            else -> Unit
        }
        expression.parts.forEach { collect(it, partly = expression is FieldRead) }
    }

    private fun ThingRead.isJudged(): Boolean = variable.toSkir() == judged && (target as? LocalRead)?.name == KEPT_VALUE

    private fun called(function: FormulaFunction) {
        if (function.readsTime) beyond += CLOCK
        if (function.rolls) beyond += ROLL
        if (function.live != null) beyond += "the live value `${function.name}`"
    }

    private fun thing(read: ThingRead) {
        val variable = read.variable.toSkir()
        when {
            read.isKey -> Unit
            read.asked.isOverridden -> beyond += overridden(variable)
            !read.isJudged() -> variables += variable
        }
    }

    /** What naming [resource] reads: its export. One that exports nothing gives a reference, which reads nothing. */
    private fun exported(
        resource: ResourceId,
        asked: ReadAs?,
    ) {
        when {
            !values.hasRows(resource) -> {
                values.export(resource)?.let(::formulasAt)
            }

            values.isGiven(resource) -> {
                given += resource
                beyond += "`${nameOf(resource)}`, which only a server knows"
            }

            asked.isOverridden -> {
                beyond += overridden(resource)
            }

            else -> {
                variables += resource
            }
        }
    }

    private val ReadAs?.isOverridden: Boolean get() = this == ReadAs.CURRENT || this == ReadAs.OVERRIDDEN

    private fun overridden(variable: ResourceId) = "what overrides make of `${nameOf(variable)}`, only what is saved"

    private fun nameOf(resource: ResourceId) = SourceEvaluationEnvironment(reads).resourceName(resource.toResourceId())

    /**
     * What reading a field of a resource reads: its formula when the resource is named here. Which resource any other
     * reference points at is not known, so a field that may hold a formula could read anything. So could a record with such
     * a field, unless only another field of it is used.
     */
    private fun field(
        read: FieldRead,
        partly: Boolean,
    ) {
        named(read.target)?.let { return formulasAt(ValueLocation.of(it).field(read.field)) }
        if (values.catalog.linkTarget(read.target.type) != null) referenced += read
        if (!behindReference(read.target)) return
        val declared = declaredField(read.target.type.unwrapNullable(), read.field) ?: return
        if (readType(declared) != declared || (!partly && holdsVar(declared))) beyond += "`${read.field}` through a reference"
    }

    /** The resource [expression] names, unless naming it reads what it exports. */
    private fun named(expression: CheckedExpression): ResourceId? =
        (expression as? ResourceRead)?.id?.toSkir()?.takeIf { values.exportOf(it) == null }

    /** Whether [expression] is a reference to a resource that is not named here, or a part of such a resource. */
    private fun behindReference(expression: CheckedExpression): Boolean =
        named(expression) == null &&
            (values.catalog.linkTarget(expression.type) != null || (expression is FieldRead && behindReference(expression.target)))

    private fun formulasAt(place: ValueLocation) {
        if (!content.add(place)) return
        reads
            .read(FormulasOf(place.resource))
            .filter { !it.changes && it.at.path.isBelow(place.path) }
            .forEach { site -> reads.read(CheckFormula(site.at))?.tree?.let(::collect) }
    }

    /** Whether a value of [type] can hold a formula in one of its fields. What a reference in it points at is not in it. */
    private fun holdsVar(
        type: TypeUse,
        seen: MutableSet<TypeUse> = mutableSetOf(),
    ): Boolean {
        val catalog = values.catalog
        val plain = type.unwrapNullable()
        if (readType(plain) != plain) return true
        val named = plain.named ?: return false
        if (catalog.linkTarget(plain) != null || !seen.add(plain)) return false
        if (named.arguments.any { holdsVar(it, seen) }) return true
        val checked = (catalog.resolve(plain) as? Resolution.Ready)?.value ?: return false
        return catalog.concreteForms(checked).any { form -> form.schema.fields.any { holdsVar(it.type, seen) } }
    }

    /** What [field] of a value of [type], or of the resources a reference of [type] points at, is declared as. */
    private fun declaredField(
        type: TypeUse,
        field: String,
    ): TypeUse? {
        val catalog = values.catalog
        val fields =
            when (val target = catalog.linkTarget(type)) {
                null -> {
                    (catalog.resolve(type) as? Resolution.Ready)?.value?.schema?.fields
                }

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
        return fields?.firstOrNull { it.key == field }?.type
    }
}

private fun TypeUse.unwrapNullable(): TypeUse = if (this is TypeUse.NullableWrapper) value.value else this

private fun ValuePath.isBelow(prefix: ValuePath): Boolean =
    segments.size >= prefix.segments.size && segments.subList(0, prefix.segments.size) == prefix.segments

private const val CLOCK = "the clock"
private const val ROLL = "a random roll"
private const val REQUIREMENT_READS = "requirement_reads_more"
private const val REQUIREMENT_UNGUARDED = "requirement_unguarded"
private const val CONDITION = "condition"
private const val DEFAULT_REFUSED = "default_refused"
