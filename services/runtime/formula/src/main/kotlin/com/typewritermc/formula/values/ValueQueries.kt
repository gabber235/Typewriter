package com.typewritermc.formula.values

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.events.KEPT_VALUE
import com.typewritermc.events.VariableOverrideDefinition
import com.typewritermc.events.VariableOverrideFields
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.InputValueDefinition
import com.typewritermc.formula.LINK_CONDITION
import com.typewritermc.formula.RecordValue
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.books.useAsKey
import com.typewritermc.formula.check.CaretPoint
import com.typewritermc.formula.check.CheckedBinding
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.FormulaCompletion
import com.typewritermc.formula.check.FormulaNames
import com.typewritermc.formula.check.FormulaReads
import com.typewritermc.formula.check.PROTAGONIST_SLOT
import com.typewritermc.formula.check.ReadPart
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.check
import com.typewritermc.formula.check.checkChanges
import com.typewritermc.formula.check.completions
import com.typewritermc.formula.check.kept
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.eval.FunctionValue
import com.typewritermc.formula.eval.evaluate
import com.typewritermc.formula.execution.AboutVariable
import com.typewritermc.formula.execution.HoldsOf
import com.typewritermc.formula.execution.VariableHolds
import com.typewritermc.formula.execution.aboutVariable
import com.typewritermc.formula.execution.namesItself
import com.typewritermc.formula.execution.thingType
import com.typewritermc.formula.execution.variableKeys
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.types.field
import com.typewritermc.types.named
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Instant

/**
 * The owners above a resource, nearest first: the one climb scopes share. It reads owners only, so a name changed in
 * some scope never reruns it, and it remembers where it has been, so an ownership loop ends; the loop itself is a
 * `relation_cycle` finding.
 */
data class OwnerChain(
    override val resource: ResourceId,
) : ResourceKey(),
    Query<ValueSource, List<ResourceId>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): List<ResourceId> {
        val seen = linkedSetOf(resource)
        val values = valuesOf(reads)
        var owner = values.owner(resource)
        while (owner != null && seen.add(owner)) owner = values.owner(owner)
        return seen.drop(1)
    }
}

/** An empty assignment uses the same schema walk as an ordinary record, including checked formula defaults. */
private fun ValueReads.input(
    resource: ResourceId,
    defaultsOf: NamedTypeUse?,
): AuthoringRecord? = if (defaultsOf == null) record(resource) else AuthoringRecord.of(TypeSelection.of(defaultsOf))

/** The formulas [resource] stores, read from its whole record along its current schema. */
data class FormulasOf(
    override val resource: ResourceId,
    val defaultsOf: NamedTypeUse? = null,
) : ResourceKey(),
    Query<ValueSource, List<FormulaSite>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): List<FormulaSite> {
        val values = valuesOf(reads)
        val record = values.input(resource, defaultsOf) ?: return emptyList()
        val sites = record.formulaSites(resource, values.catalog)
        val about = values.aboutVariable(resource, record.configuration.definition) ?: return sites
        return sites.map { site ->
            if (site.isKeyLine(record.configuration.definition, values)) return@map site.inside()
            val follows =
                about.fields.any { field ->
                    site.at.path.segments
                        .startsWith(field.segments)
                }
            if (follows) values.about(about, site) else site
        }
    }
}

/** Whether this formula says which key an override is about. */
private fun FormulaSite.isKeyLine(
    type: TypeDefinitionId,
    values: ValueReads,
): Boolean =
    at.path.segments.startsWith(VariableOverrideFields.keys.path.segments) &&
        values.catalog.isNominalSubtype(type, VariableOverrideDefinition.id)

/** This formula of a key, which calls the player inside the audience its override hangs under `protagonist`. */
private fun FormulaSite.inside(): FormulaSite {
    val player = FunctionParameterUse(name = PROTAGONIST_SLOT, type = ProtagonistDefinition.id.use())
    return copy(expected = expected.copy(context = expected.context + player))
}

/**
 * This formula of a requirement, an event or an override [about] a variable, which also reads the keys of that by name. With fields its
 * value is a thing, which has a name of its own, so `value` can be compared and what is asked of a thing can be asked of it.
 * In an override `value` is one field of that, and the name of the key Typewriter fills in is the thing.
 * From outside the reusable book of the variable, it also reads which use it is about.
 */
context(reads: QueryReads<ValueSource>)
private fun ValueReads.about(
    about: AboutVariable,
    site: FormulaSite,
): FormulaSite {
    val variable = about.variable
    val holds = reads.read(HoldsOf(variable))
    val isThing = about.asThing && holds is VariableHolds.Things
    val itself = if (about.asThing) null else namesItself(variable, holds)
    val own = site.expected.context.map { if (isThing && it.name == KEPT_VALUE) it.copy(type = thingType(variable)) else it }
    val keys =
        variableKeys(variable.toResourceId()).map { key ->
            FunctionParameterUse(name = key.name, type = if (key == itself) thingType(variable) else key.type)
        } +
            listOfNotNull(useAsKey(variable, site.at.resource)?.let { FunctionParameterUse(name = it.name, type = it.type) })
    return site.copy(expected = site.expected.copy(context = own + keys.filter { key -> own.none { it.name == key.name } }))
}

/**
 * The formula stored at [at] itself, or null when none is. A reader of one formula reads it here, so changing another
 * formula of the same resource leaves that reader alone.
 */
data class FormulaAt(
    val at: ValueLocation,
    val defaultsOf: NamedTypeUse? = null,
) : Query<ValueSource, FormulaSite?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): FormulaSite? = reads.read(FormulasOf(at.resource, defaultsOf)).firstOrNull { it.at == at }
}

/** The formulas a read of the value at [at] can run, as [readAt] picks them, apart from every other of its resource. */
data class FormulasIn(
    val at: ValueLocation,
    val defaultsOf: NamedTypeUse? = null,
) : Query<ValueSource, List<FormulaSite>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): List<FormulaSite> = reads.read(FormulasOf(at.resource, defaultsOf)).readAt(at)
}

/** The formula that gives what [at] lies inside, as [computedAbove] finds it. */
data class FormulaAbove(
    val at: ValueLocation,
) : Query<ValueSource, ComputedAbove?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): ComputedAbove? {
        // Nothing lies above a field of the resource itself, so reading one follows no other field.
        if (at.path.segments.size < 2) return null
        val values = valuesOf(reads)
        return values.record(at.resource)?.computedAbove(at.resource, at.path, values.catalog)
    }
}

/** The checked formula at [at], or null when no formula is stored there or it is not checked. */
data class CheckFormula(
    val at: ValueLocation,
    val defaultsOf: NamedTypeUse? = null,
) : Query<ValueSource, CheckedFormula?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): CheckedFormula? {
        val site = reads.read(FormulaAt(at, defaultsOf)) ?: return null
        if (site.computedAtFunction) return null
        return site.checked(at.takeIf { defaultsOf == null })
    }
}

/** The type of each value the changes of [resource] keep for the entries after it, by name. */
data class KeptTypes(
    override val resource: ResourceId,
) : ResourceKey(),
    Query<ValueSource, Map<String, TypeUse>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Map<String, TypeUse> {
        val site = reads.read(FormulasOf(resource)).singleOrNull { it.changes && it.holder.path.segments.size == 1 } ?: return emptyMap()
        return reads.read(CheckFormula(site.at))?.kept().orEmpty()
    }
}

/**
 * What is known where the formula at [at] runs. What a link fills in is only worked out once the condition of that link is
 * met, so it knows what that condition found out.
 */
data class KnownAt(
    val at: ValueLocation,
) : Query<ValueSource, Map<ReadPart, TypeUse>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Map<ReadPart, TypeUse> {
        val link = valuesOf(reads).linkFilledAt(at) ?: return emptyMap()
        val condition = reads.read(FormulasIn(link.copy(path = link.path.field(LINK_CONDITION)))).singleOrNull() ?: return emptyMap()
        return reads.read(CheckFormula(condition.at))?.known.orEmpty()
    }
}

/** The link that fills in an input with what [at] is part of, or null when it is part of no such thing. */
private fun ValueReads.linkFilledAt(at: ValueLocation): ValueLocation? {
    val segments = at.path.segments
    return segments.indices.reversed().firstNotNullOfOrNull { index ->
        // A link lists what it fills in, so an item of that list is two steps below the link.
        if (index < 2 || segments[index] !is PathSegment.ItemWrapper) return@firstNotNullOfOrNull null
        val filled = value(at.copy(path = ValuePath(segments = segments.take(index + 1)))) as? Availability.Available
        val type = (filled?.value as? DataValue.NamedWrapper)?.value?.actualType
        if (type?.definition == InputValueDefinition.id) at.copy(path = ValuePath(segments = segments.take(index - 1))) else null
    }
}

/**
 * Checks [formula], the stored one unless given, the way this position reads it: as changes where it holds changes,
 * and as a value elsewhere. Names resolve from [place].
 */
context(reads: QueryReads<ValueSource>)
fun FormulaSite.checked(
    place: ValueLocation?,
    formula: StoredFormula = this.formula,
): CheckedFormula =
    with(SourceFormulaEnvironment(place, reads, place = this.place)) {
        if (changes) {
            formula.checkChanges(formula.writable(), expected.context).formula
        } else {
            formula.check(expected)
        }
    }

/** What can be written at [point] of [formula], which holds its source, where this position is. Names resolve from [place]. */
context(reads: QueryReads<ValueSource>)
fun FormulaSite.completions(
    place: ValueLocation,
    formula: StoredFormula,
    point: CaretPoint,
    names: FormulaNames,
): List<FormulaCompletion> =
    context(SourceFormulaEnvironment(place, reads, place = this.place), names) {
        val writable = if (changes) formula.writable() else null
        formula.completions(point, expected.context, expected.parameters, expected.result, writable)
    }

/** The variables this formula names, which changes can write. */
context(reads: QueryReads<ValueSource>)
private fun StoredFormula.writable(): Set<com.typewritermc.types.ResourceId> {
    val values = valuesOf(reads)
    return references.mapNotNull { it.target }.filter { values.writable(it.toSkir()) }.toSet()
}

/**
 * The value at [at] with the [context] values its formula reads, keyed by both, after a formula's memo key
 * (formula-language.md, What a formula reads): a plain value as stored, a computed one by running its formula, and a
 * function's body as a function value without running it, whose reads land on whoever calls it. The one boundary: every
 * evaluation failure becomes [Evaluation.Failed], so it is memoized and never escapes to a reader. A formula with
 * problems, an impure one, or one whose context [context] does not fill, as a realm leaves it empty, is not evaluated.
 *
 * Without [now], a formula that reads the clock fails with NoTime, and without [run] one that rolls anew where it runs
 * fails with NoRun. [asked] asks again with what is missing. The value is that of the copy with [path], whose formula
 * reads what is in the same copy.
 */
data class Evaluate(
    val at: ValueLocation,
    val context: Map<String, Any?> = emptyMap(),
    val defaultsOf: NamedTypeUse? = null,
    val now: Instant? = null,
    val run: FormulaRun? = null,
    val path: InstancePath = InstancePath(),
) : Query<ValueSource, Evaluation<Any?>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Evaluation<Any?> =
        try {
            evaluate()
        } catch (failed: FailedEvaluation) {
            Evaluation.Failed(at, failed.reason)
        }

    context(reads: QueryReads<ValueSource>)
    private fun evaluate(): Evaluation<Any?> {
        val site = reads.read(FormulasIn(at, defaultsOf)).firstOrNull { it.holder == at } ?: return Evaluation.Value(stored())
        if (site.computedAtFunction || site.changes) return Evaluation.NotEvaluated
        val checked = reads.read(CheckFormula(site.at, defaultsOf)) ?: return Evaluation.NotEvaluated
        if (checked.problems.isNotEmpty()) return Evaluation.NotEvaluated
        if (!valuesOf(reads).canAnswer(checked.reads)) return Evaluation.NotEvaluated
        // Each read must have an input. An unused slot does not require the capability on this host.
        val slots = site.given + checked.reads.undeclaredSlots
        if (checked.reads.context.any { it !in context }) return Evaluation.NotEvaluated
        val locals = slots.filter { it.name in context }.associate { it.name to context[it.name] }
        if (site.body) {
            val parameters = site.expected.parameters.map { CheckedBinding.Named(it.name, it.type) }
            return Evaluation.Value(FunctionValue(checked.tree, parameters, locals, at, path = path))
        }
        val rolls = if (site.runs) run else FormulaRun.Once
        return with(SourceEvaluationEnvironment(reads, locals, now?.let { { it } }, at, rolls, path)) { checked.tree.evaluate(locals, at) }
    }

    /**
     * The plain value stored at [at], through the walk. A plain Var gives its value, which keeps T in its value field. A
     * part a formula gives stays deferred, so a change of it reruns only who reads that part.
     */
    context(reads: QueryReads<ValueSource>)
    private fun stored(): Any? {
        val values = valuesOf(reads)
        val catalog = values.catalog
        val record = values.input(at.resource, defaultsOf) ?: throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
        val position = record.positionAt(at.resource, at.path, catalog) ?: throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
        val value = position.value
        if (value == DataValue.UNFILLED) throw FailedEvaluation(FormulaFailure.Unfilled(at))
        val plain = (value as? DataValue.NamedWrapper)?.value?.takeIf { it.actualType.definition == VarValueDefinition.id }
        if (plain == null) {
            if (position.declared.isVar()) throw FailedEvaluation(FormulaFailure.Dependency(at.resource))
            return position.toFormulaValue(catalog, defaultsOf)
        }
        // The declared type has every alias replaced, while the stored one may name a Var or a function through one.
        val held = catalog.expand(plain.actualType.arguments.first())
        val inner = (plain.payload as? DataValue.RecordWrapper)?.field("value") ?: DataValue.UNFILLED
        return position.below(held, inner, at.field("value")).toFormulaValue(catalog, defaultsOf)
    }

    /** Sorted, so the value is equal whichever member a pass entered first, and readers keep early cutoff. */
    override fun onCycle(members: Set<GraphKey<*>>): Evaluation<Any?> =
        Evaluation.Failed(
            at,
            FormulaFailure.Cycle(
                members
                    .filterIsInstance<Evaluate>()
                    .map { it.at.resource }
                    .distinct()
                    .sortedBy { it.value },
            ),
        )
}

/** Capture a graph key, never the active read transaction, in a closure. Whoever uses it supplies the time. */
internal data class DeferredQuery(
    val at: ValueLocation,
    val query: EvaluateConfiguration,
)

/** The inputs of reachable formulas, including lower sources only where inherited is read. */
data class ConfigurationRequirements(
    val start: ConfigurationCursor,
) : Query<ValueSource, ConfigurationDependencies> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): ConfigurationDependencies {
        val inputs = linkedSetOf<FunctionParameterUse>()
        var cursor = start
        while (true) {
            val source = reads.read(cursor)
            if (source == null) {
                cursor.fallback()?.let { inputs.includeFormulas(it.at, it.owner) }
                return ConfigurationDependencies(inputs, null)
            }
            if (!inputs.includeFormulas(source.at, null, source.projection)) return ConfigurationDependencies(inputs, source)
            cursor = source.inherited
        }
    }

    context(reads: QueryReads<ValueSource>)
    private fun ConfigurationCursor.fallback(): ConfigurationFallback? {
        val style = sources.style.named ?: return null
        return reads.read(ConfigurationDefault(style, ValueLocation(resource = sources.section, path = field)))
    }

    /** Return whether the formula of the contribution needs the next one. One inside its plain value never does. */
    context(reads: QueryReads<ValueSource>)
    private fun MutableSet<FunctionParameterUse>.includeFormulas(
        at: ValueLocation,
        defaultsOf: NamedTypeUse?,
        projection: ValuePath = ValuePath.root,
    ): Boolean {
        var inherits = false
        for (site in reads.read(FormulasIn(at, defaultsOf)).readAt(at, projection)) {
            val used = reads.read(CheckFormula(site.at, defaultsOf))?.reads ?: continue
            for (slot in site.given) {
                if (site.inherits && slot.name == "inherited") continue
                if (used.needs(slot)) add(slot)
            }
            addAll(used.engines)
            if (site.inherits && "inherited" in used.context) inherits = true
        }
        return inherits
    }
}

private fun FormulaReads.needs(slot: FunctionParameterUse): Boolean = slot.name in context || (stored && slot.name == "protagonist")

data class ConfigurationDependencies(
    val inputs: Set<FunctionParameterUse>,
    val terminal: ConfigurationContribution?,
)

/** What the sources of [cursor] give for its field. A source may need [now] or [run], as [Evaluate] does. */
data class EvaluateConfiguration(
    val cursor: ConfigurationCursor,
    val context: Map<String, Any?> = emptyMap(),
    val now: Instant? = null,
    val run: FormulaRun? = null,
    val path: InstancePath = InstancePath(),
) : Query<ValueSource, Evaluation<Any?>> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Evaluation<Any?> {
        val contribution = reads.read(cursor)
        if (contribution != null) return supplied(contribution)
        val style = cursor.sources.style.named ?: return Evaluation.NotEvaluated
        val fallback = reads.read(ConfigurationDefault(style, at))
        val owner = fallback?.owner ?: style
        val result = reads.read(Evaluate(fallback?.at ?: at, context, defaultsOf = owner, now = now, run = run, path = path))
        return if (result is Evaluation.Failed) result.copy(defaultsOf = owner) else result
    }

    context(reads: QueryReads<ValueSource>)
    private fun supplied(source: ConfigurationContribution): Evaluation<Any?> {
        val site = reads.read(FormulasIn(source.at)).firstOrNull { it.holder == source.at }
        val suppliedContext =
            if (site?.inherits == true) {
                val tail = DeferredQuery(source.at, EvaluateConfiguration(source.inherited, context, path = path))
                context + ("inherited" to tail)
            } else {
                context
            }
        val result = evaluated(source.at, suppliedContext, time, run, path = path)
        if (result !is Evaluation.Value || source.projection.segments.isEmpty()) return result
        // A part that fails is named where it sits, not as a failure of the contribution around it.
        val environment = SourceEvaluationEnvironment(reads, context, time, run = run, path = path).naming()
        return try {
            var value = result.value
            for (segment in source.projection.segments) {
                val key = (segment as? PathSegment.FieldWrapper)?.value?.name ?: return Evaluation.NotEvaluated
                val record = value as? RecordValue ?: return Evaluation.NotEvaluated
                if (key !in record.fields) return Evaluation.NotEvaluated
                value = environment.resolve(record.fields[key])
            }
            Evaluation.Value(value)
        } catch (failure: FailedEvaluation) {
            failure.origin ?: Evaluation.Failed(source.at, failure.reason)
        }
    }

    private val time get() = now?.let { { it } }

    private val at get() = ValueLocation(resource = cursor.sources.section, path = cursor.field)

    override fun onCycle(members: Set<GraphKey<*>>): Evaluation<Any?> = Evaluate(at).onCycle(members)
}
