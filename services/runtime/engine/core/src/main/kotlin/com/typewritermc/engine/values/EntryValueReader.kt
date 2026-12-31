package com.typewritermc.engine.values

import com.typewritermc.authoring.append
import com.typewritermc.authoring.of
import com.typewritermc.engine.events.ChainSeed
import com.typewritermc.engine.events.EventOrigin
import com.typewritermc.engine.events.GoingOn
import com.typewritermc.engine.events.originOf
import com.typewritermc.engine.events.seed
import com.typewritermc.events.ConfigurationRoot
import com.typewritermc.events.RecordRoot
import com.typewritermc.events.ResourceReader
import com.typewritermc.events.Triggered
import com.typewritermc.events.Values
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.formula.chain.ownField
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.EngineSlot
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.check.mayBeAbsent
import com.typewritermc.formula.check.readType
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.eval.FunctionValue
import com.typewritermc.formula.eval.call
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.formula.execution.AskedOverrides
import com.typewritermc.formula.execution.captureChanges
import com.typewritermc.formula.execution.takenAlong
import com.typewritermc.formula.execution.variableOfThing
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.ConfigurationCursor
import com.typewritermc.formula.values.ConfigurationRequirements
import com.typewritermc.formula.values.Evaluate
import com.typewritermc.formula.values.EvaluateConfiguration
import com.typewritermc.formula.values.FormulaAbove
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasIn
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.GivenPart
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.asked
import com.typewritermc.formula.values.readable
import com.typewritermc.formula.values.slots
import com.typewritermc.formula.values.storedAt
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.stored.Changes
import com.typewritermc.types.Resource
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.FunctionTypeUse
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import java.time.Clock
import java.util.UUID
import kotlin.time.Instant

/**
 * How an entry reader reaches the engine graph: [run] gives the block reads of one revision, as [values] for what the
 * read gives and [facts] for what is worth keeping however the read is made, such as each formula's check. A handler
 * reads values inline, keeping nothing, and facts pinned, so a publication checks each formula once. [run] retries the
 * block at the newest revision when a newer one overtook it.
 */
interface EntryReads {
    suspend fun <T> run(block: (values: QueryReads<EngineState>, facts: QueryReads<EngineState>) -> T): T
}

/**
 * The one entry reader of an engine. A value is read at the location of the scope's resource and path, so a scope that
 * outlives its publication reads the one applied now: a plain value as stored, decoded as its declared type, a `Var` as
 * its value for the scope through [Evaluate], its formula given the scope's subject as `protagonist` and each other
 * context parameter the record of its type from the scope's context, such as the `event`. A place inside what a formula
 * gives is read out of that value. What it rolls comes from the event or chain the scope is of. Nothing stored reads as
 * null.
 * A formula with problems or a failed evaluation throws [FormulaReadException], which fails the handler or derive.
 */
class EntryValueReader(
    private val reads: EntryReads,
    private val clock: Clock,
) : ResourceReader {
    override suspend fun read(
        scope: RecordRoot,
        path: ValuePath,
    ): Any? {
        val result = resolve(scope, path, null)
        if (result !is CallableField) return result

        // Keep only the address. Every invocation opens a fresh graph read, even after a republish.
        suspend fun call(vararg arguments: Any?) = resolve(scope, path, Invocation(result.type, arguments.toList()))
        val none: suspend () -> Any? = { call() }
        val one: suspend (Any?) -> Any? = { a -> call(a) }
        val two: suspend (Any?, Any?) -> Any? = { a, b -> call(a, b) }
        val three: suspend (Any?, Any?, Any?) -> Any? = { a, b, c -> call(a, b, c) }
        return when (result.type.parameters.size) {
            0 -> none
            1 -> one
            2 -> two
            3 -> three
            else -> throw FormulaReadException("A formula callable takes at most three values.")
        }
    }

    private suspend fun resolve(
        scope: RecordRoot,
        path: ValuePath,
        invocation: Invocation?,
    ): Any? {
        // Taken before the block, so a retry at a newer revision still reads one time.
        val now = clock.evaluationTime()
        return reads.run { values, facts -> with(values) { scope.valueAt(path, facts, now, invocation) } }
    }

    /** What [block] makes of reads at one revision and one time. It can run again, so it changes nothing itself. */
    internal suspend fun <T> atOnce(block: ReadAtOnce.() -> T): T {
        // Taken before the block, so a retry at a newer revision still reads one time.
        val now = clock.evaluationTime()
        return reads.run { values, facts -> ReadAtOnce(values, facts, now).block() }
    }

    override suspend fun has(
        scope: RecordRoot,
        path: ValuePath,
    ): Boolean = reads.run { values, _ -> with(values) { scope.stored(path) }?.isEmpty() == false }

    override suspend fun items(
        scope: RecordRoot,
        path: ValuePath,
    ): List<ItemId> = atOnce { items(scope, path) }
}

/** Reads of one revision at the time [now], so no change comes between two of them. What stays kept is read through [facts]. */
internal class ReadAtOnce(
    private val values: QueryReads<EngineState>,
    private val facts: QueryReads<EngineState>,
    private val now: Instant,
) {
    fun <T> at(key: GraphKey<T>): T = values.read(key)

    /** As [ResourceReader.read] reads it. */
    fun value(
        scope: RecordRoot,
        path: ValuePath,
    ): Any? = with(values) { scope.valueAt(path, facts, now) }

    /** The [value], or why it cannot be read. */
    fun result(
        scope: RecordRoot,
        path: ValuePath,
    ): Result<Any?> =
        try {
            Result.success(value(scope, path))
        } catch (failure: FormulaReadException) {
            Result.failure(failure)
        }

    /** As [ResourceReader.items] reads them. */
    fun items(
        scope: RecordRoot,
        path: ValuePath,
    ): List<ItemId> =
        when (val stored = with(values) { scope.stored(path) }?.unwrapped()) {
            is DataValue.ListValueWrapper -> stored.value.items.map { it.id }
            is DataValue.SetValueWrapper -> stored.value.items.map { it.id }
            is DataValue.MapValueWrapper -> stored.value.rows.map { it.id }
            else -> emptyList()
        }

    /**
     * What was dropped of the things that the formulas of the entry of [scope] need of its chain, by the name of its variable,
     * or null when all of that is there. What only a link of the entry reads ends that link alone.
     */
    fun droppedFor(scope: Values<*>): String? {
        val environment = SourceEvaluationEnvironment(values, time = { now }, path = scope.resource.path)
        return facts
            .read(ThingsNeeded(scope.resource))
            .firstNotNullOfOrNull { name -> (scope.output(name) as? Identity)?.let(environment::goneOf) }
            ?.let(environment::resourceName)
    }
}

context(values: QueryReads<EngineState>)
private fun RecordRoot.valueAt(
    path: ValuePath,
    facts: QueryReads<EngineState>,
    now: Instant,
    invocation: Invocation? = null,
): Any? {
    val field =
        when (this) {
            is ConfigurationRoot -> field(path, facts)
            is Values<*> -> entryField(locationOf(path), resource.resource.value)
        } ?: return null
    val scope =
        when (this) {
            is Values<*> -> this
            is ConfigurationRoot -> entry
        }
    return field.evaluate(facts, { now }, scope.run(), invocation, scope?.resource?.path ?: InstancePath()) { parameter, environment ->
        val current = scope ?: throw FormulaReadException("No entry supplies ${parameter.name}.")
        current.contextValue(parameter, environment)
    }
}

/**
 * The value at [at] in the applied publication, read through [facts] for what is kept: null when nothing is stored there,
 * a plain value as stored, a `Var` as its value through [Evaluate], each context parameter its formula declares given by
 * [contextOf] and what reads the clock evaluated at the [EngineTime]. It is read as the copies of [instance] have it. The answer is kept, so what rolls does so once. A
 * formula with problems or a failed evaluation throws [FormulaReadException], naming [owner].
 */
context(values: QueryReads<EngineState>)
internal fun valueAt(
    at: ValueLocation,
    facts: QueryReads<EngineState>,
    owner: String,
    instance: InstancePath,
    contextOf: (FunctionParameterUse, SourceEvaluationEnvironment) -> Any?,
): Any? = entryField(at, owner)?.evaluate(facts, { facts.read(EngineTime) }, FormulaRun.Once, instance = instance, contextOf = contextOf)

/**
 * What a formula reads that is asked of someone rather than by a chain, such as a book's condition or an audience's
 * criterion: that [protagonist], when there is one, this engine, and what [more] gives for any other parameter, already
 * as a formula takes it. No chain brings anything along, so an output reads as one that did not come. [owner] names what
 * the formula belongs to.
 */
context(values: QueryReads<EngineState>)
internal fun askedOf(
    protagonist: Protagonist?,
    owner: String,
    more: (FunctionParameterUse) -> Any? = { null },
): (FunctionParameterUse, SourceEvaluationEnvironment) -> Any? =
    { parameter, environment ->
        val known =
            when (parameter.name) {
                PROTAGONIST -> protagonist
                EngineSlot.Local.slot -> values.read(ThisEngine)
                else -> null
            }
        known?.let { bindingOf(parameter.type).toValueAny(it, environment) }
            ?: more(parameter)
            ?: if (parameter.mayBeAbsent) {
                null
            } else {
                throw FormulaReadException("The formula of $owner reads ${parameter.name}, which it does not have.")
            }
    }

context(values: QueryReads<EngineState>)
private fun entryField(
    at: ValueLocation,
    owner: String,
): FieldRead? {
    values.read(FormulaAbove(at))?.let { above -> return FieldRead(above.holder, above.declared, owner, within = above.rest) }
    val (declared, stored) = values.read(StoredAt(at)) ?: return null
    return if (stored.isEmpty()) null else FieldRead(at, declared, owner)
}

private class CallableField(
    val type: FunctionTypeUse,
)

internal class Invocation(
    val type: FunctionTypeUse,
    val arguments: List<Any?>,
) {
    fun call(
        function: FunctionValue,
        environment: SourceEvaluationEnvironment,
    ): Evaluation<Any?> {
        val inputs =
            arguments.zip(type.parameters) { value, parameter ->
                environment.binding(parameter.type).toValueAny(value, environment)
            }
        return with(environment) { function.call(inputs) }
    }
}

/**
 * The selected source, the requested result type and, for a configuration, the remaining sources. [within] leads from
 * that source to the place read, when a formula gives what that place lies inside.
 */
internal class FieldRead(
    private val at: ValueLocation,
    private val declared: TypeUse,
    private val owner: String,
    private val cursor: ConfigurationCursor? = null,
    private val defaultsOf: NamedTypeUse? = null,
    private val within: List<PathSegment> = emptyList(),
) {
    context(values: QueryReads<EngineState>)
    fun evaluate(
        facts: QueryReads<EngineState>,
        time: () -> Instant,
        run: FormulaRun,
        invocation: Invocation? = null,
        instance: InstancePath = InstancePath(),
        contextOf: (FunctionParameterUse, SourceEvaluationEnvironment) -> Any?,
    ): Any? {
        val type = readType(declared)
        val signature = (type as? TypeUse.FunctionWrapper)?.value
        if (signature != null && invocation == null) return CallableField(signature)
        if (invocation != null && invocation.type != signature) throw FormulaReadException("The signature of $owner changed.")
        val sites = facts.read(FormulasIn(at, defaultsOf))
        val site = sites.firstOrNull { it.holder == at }
        val environment = SourceEvaluationEnvironment(values, time = time, place = at, run = run, path = instance)
        if (site?.changes == true) {
            val checked = facts.read(CheckFormula(site.at, defaultsOf))
            return changes(facts, WrittenChanges(site, checked), environment, instance, contextOf)
        }
        // Every part of the value is evaluated in this one context.
        val context = inputs(facts, sites).associate { it.name to readable(it, contextOf(it, environment), facts, environment) }
        val whole = SourceEvaluationEnvironment(values, context, time, at, run, instance)
        val evaluated =
            asked(time, run) { now, rolled ->
                if (cursor == null) {
                    Evaluate(at, context, now = now, run = rolled, path = instance)
                } else {
                    EvaluateConfiguration(cursor, context, now, rolled, instance)
                }
            }
        val result = invokeIfRequested(evaluated, invocation, whole)
        val part =
            when (result) {
                is Evaluation.Value -> whole.part(signature?.result ?: type, result.value, within, at)
                is Evaluation.Failed -> result
                Evaluation.NotEvaluated -> Evaluation.NotEvaluated
            }
        return native(part, whole) { place ->
            val failing = sites.firstOrNull { it.holder == place }
            failing
                ?.let { facts.read(CheckFormula(it.at, defaultsOf)) }
                ?.problems
                .orEmpty()
                .joinToString { it.message }
        }
    }

    private fun invokeIfRequested(
        evaluated: Evaluation<Any?>,
        invocation: Invocation?,
        environment: SourceEvaluationEnvironment,
    ): Evaluation<Any?> {
        if (invocation == null || evaluated !is Evaluation.Value) return evaluated
        val function = evaluated.value as? FunctionValue ?: throw FormulaReadException("$owner has no callable value at $at.")
        return invocation.call(function, environment)
    }

    private fun readable(
        slot: FunctionParameterUse,
        given: Any?,
        facts: QueryReads<EngineState>,
        environment: SourceEvaluationEnvironment,
    ): Any? =
        try {
            with(facts) { slot.readable(given, at, environment) }
        } catch (failed: FailedEvaluation) {
            throw FormulaReadException("$owner failed to read $at: ${failed.reason}.", failed, failed.reason)
        }

    private fun inputs(
        facts: QueryReads<EngineState>,
        sites: List<FormulaSite>,
    ): Collection<FunctionParameterUse> {
        if (cursor != null) return facts.read(ConfigurationRequirements(cursor)).inputs
        return with(facts) { sites.slots(defaultsOf) { slot, used -> slot.name == PROTAGONIST || slot.name in used } }
    }

    /** The changes at [site], [checked] when there is a formula, with the [slots] that say what they are given. */
    private class WrittenChanges(
        val site: FormulaSite,
        val checked: CheckedFormula?,
    ) {
        val slots: List<FunctionParameterUse> = site.given + checked?.reads?.undeclaredSlots.orEmpty()
    }

    /** Capture inputs now. The stored transaction evaluates the changes when the chain completes. */
    context(values: QueryReads<EngineState>)
    private fun changes(
        facts: QueryReads<EngineState>,
        written: WrittenChanges,
        environment: SourceEvaluationEnvironment,
        instance: InstancePath,
        contextOf: (FunctionParameterUse, SourceEvaluationEnvironment) -> Any?,
    ): Changes {
        val checked = written.checked
        if (checked?.problems?.isEmpty() != true) throw FormulaReadException("Invalid changes at $at: ${checked?.problems}")
        val slots = written.slots
        val given = slots.associate { it.name to contextOf(it, environment) }
        val captured =
            captureChanges(at, slots, { bindingOf(it) }, instance) { slot, codec -> codec.fromValueAny(given[slot.name], environment) }
        if (facts.read(AskedOverrides(written.site.at, savedAlone = true)).isEmpty()) return captured
        val locals = slots.associate { it.name to readable(it, given[it.name], facts, environment) }
        val seed = UUID.randomUUID().toString()
        return captured.copy(overridden = with(facts) { checked.takenAlong(environment, locals, written.site.at, seed) }, seed = seed)
    }

    context(values: QueryReads<EngineState>)
    private fun native(
        result: Evaluation<GivenPart?>,
        environment: SourceEvaluationEnvironment,
        problemsAt: (ValueLocation) -> String,
    ): Any? =
        when (result) {
            is Evaluation.Value -> {
                result.value?.let { part -> part.value?.let { bindingOf(part.type).fromValueAny(it, environment) } }
            }

            is Evaluation.Failed -> {
                val problems = problemsAt(result.at)
                val because = if (problems.isEmpty()) "${result.reason}" else "its formula has problems: $problems"
                throw FormulaReadException("$owner failed to read ${result.at}: $because.", reason = result.reason)
            }

            Evaluation.NotEvaluated -> {
                throw FormulaReadException("The formula of $owner at ${at.path} has problems: ${problemsAt(at)}.")
            }
        }
}

/** The things that formulas of [entry] read of a chain and cannot do without, other than the formulas on its links. */
private data class ThingsNeeded(
    val entry: ResourceIdentity<*>,
) : Query<EngineState, Set<OutputName>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Set<OutputName> {
        val links = reads.read(ChainsPublished)?.linkFields(entry).orEmpty()
        return reads
            .read(FormulasOf(entry.resource.toSkir()))
            .filterNot { it.at.path.ownField in links }
            .flatMap {
                reads
                    .read(CheckFormula(it.at))
                    ?.reads
                    ?.outputs
                    .orEmpty()
            }.filter { variableOfThing(it.type) != null }
            .mapTo(linkedSetOf()) { it.name }
    }
}

/**
 * The declared type at [at] and the value stored there, or null when no schema reaches it. It reads the whole record,
 * and its answer cuts off: a reader of it reruns only when the value at [at] itself differs.
 */
internal data class StoredAt(
    val at: ValueLocation,
) : Query<ValueSource, Pair<TypeUse, DataValue>?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): Pair<TypeUse, DataValue>? {
        val values = valuesOf(reads)
        return values.record(at.resource)?.storedAt(at.resource, at.path, values.catalog)
    }
}

context(values: QueryReads<EngineState>)
private fun RecordRoot.stored(path: ValuePath): DataValue? =
    when (this) {
        is Values<*> -> values.read(StoredAt(locationOf(path)))?.second
        is ConfigurationRoot -> storedField(path)
    }

/**
 * What the formulas of this scope roll from: its chain for a step of one, the event for an entry asked about it. Any other
 * scope is of nothing that happens again.
 */
private fun Values<*>?.run(): FormulaRun {
    val id =
        if (this is Triggered ||
            this is GoingOn
        ) {
            context.get(ChainSeed::class)?.chain
        } else {
            this?.context?.get(OccurrenceId::class)?.seed
        }
    return id?.let(FormulaRun::Of) ?: FormulaRun.Once
}

private fun Values<*>.locationOf(path: ValuePath): ValueLocation = ValueLocation.of(resource.resource.toSkir()).append(path)

internal fun DataValue.isEmpty(): Boolean = this == DataValue.UNFILLED || this == DataValue.NULL

private tailrec fun DataValue.unwrapped(): DataValue = if (this is DataValue.NamedWrapper) value.payload.unwrapped() else this

/** The binding of [type] in the applied publication's catalog. */
context(reads: QueryReads<EngineState>)
internal fun bindingOf(type: TypeUse) =
    valuesOf(reads).let { values ->
        val checked =
            when (val resolved = values.catalog.resolve(type)) {
                is Resolution.Ready -> resolved.value
                is Resolution.Invalid -> throw FormulaReadException("The type $type does not resolve: ${resolved.diagnostics}.")
            }
        values.bindings.bind(checked)
    }

/**
 * A named step input takes precedence over a chain record of the same type, even when explicitly null.
 * Where the place of the formula declares a protagonist, that is the subject. An output is what the entry that
 * produced it last gave this chain, so neither an input nor a record of its type ever stands in for it.
 */
context(reads: QueryReads<EngineState>)
private fun Values<*>.contextValue(
    parameter: FunctionParameterUse,
    environment: SourceEvaluationEnvironment,
): Any? {
    val binding = bindingOf(parameter.type)
    OutputName.of(parameter.name)?.let { name ->
        // A `let` can give another type by now than when the chain passed it. That value is not the one this formula reads.
        val given = output(name)?.takeIf { reads.read(AppliedContent).chains?.takes(parameter.type, it) != false }
        if (given == null && !parameter.mayBeAbsent) {
            val entry = resource.resource.value
            throw FormulaReadException("$entry reads ${name.output} of ${name.producer.value}, which this chain did not bring along.")
        }
        return given?.let { binding.toValueAny(it, environment) }
    }
    EngineSlot.of(parameter.name)?.let { slot -> return engineOf(slot)?.let { binding.toValueAny(it, environment) } }
    if (parameter.name != PROTAGONIST && parameter.name in context.inputs) {
        return binding.toValueAny(context.inputs.getValue(parameter.name), environment)
    }
    val value =
        when (parameter.name) {
            PROTAGONIST -> protagonistOfSubject()
            else -> context.all.firstOrNull { record -> binding.nativeClass?.isInstance(record) == true }
        } ?: throw FormulaReadException("${resource.resource.value} reads ${parameter.name}, which this run does not have.")
    return binding.toValueAny(value, environment)
}

private fun Values<*>.protagonistOfSubject(): Protagonist? = subject?.protagonist

/** The player this runs for, which an entry that only ever begins for one has. */
internal fun Values<*>.player(): Protagonist =
    checkNotNull(protagonistOfSubject()) { "The entry ${resource.resource.value} runs for no player." }

/** The protagonist this is, or whose session it is, or null when it is neither. */
internal val Identity.protagonist: Protagonist?
    get() =
        when (this) {
            is Protagonist -> this
            is Session -> protagonist
            else -> null
        }

/** The engine [slot] names for this run, or null when it is that of an output the chain did not bring along. */
context(reads: QueryReads<EngineState>)
private fun Values<*>.engineOf(slot: EngineSlot): Engine? {
    val origin =
        when (slot) {
            EngineSlot.Local -> {
                null
            }

            is EngineSlot.Of -> {
                val name = OutputName.of(slot.origin)
                if (name != null && output(name) == null) return null
                if (name == null) context.get(EventOrigin::class) else context.originOf(producer(name))
            }
        } ?: return reads.read(ThisEngine)
    return origin.engine
        ?: throw FormulaReadException(
            "${resource.resource.value} asks the server its event came from, and nothing says which that is. Pass `engine` by name.",
        )
}

private fun Values<*>.producer(name: OutputName) = ResourceIdentity<Resource>(name.producer, resource.path)

/**
 * What the producer of [name] gave this chain, or what a link into it filled in, as the instance of it this entry belongs
 * to. Null when there is nothing.
 */
private fun Values<*>.output(name: OutputName): Any? {
    val producer = producer(name)
    return context.outputs[producer]?.get(name.output) ?: context.filled[producer]?.get(name.output)
}

/** The context parameter a formula reads the protagonist it runs for through. */
internal const val PROTAGONIST = "protagonist"
