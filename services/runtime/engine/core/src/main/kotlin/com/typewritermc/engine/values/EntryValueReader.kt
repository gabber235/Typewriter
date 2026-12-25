package com.typewritermc.engine.values

import com.typewritermc.authoring.append
import com.typewritermc.authoring.of
import com.typewritermc.engine.events.ChainSeed
import com.typewritermc.engine.events.seed
import com.typewritermc.events.ConfigurationRoot
import com.typewritermc.events.RecordRoot
import com.typewritermc.events.ResourceReader
import com.typewritermc.events.Triggered
import com.typewritermc.events.Values
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.formula.check.CheckedFormula
import com.typewritermc.formula.check.readType
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.FunctionValue
import com.typewritermc.formula.eval.call
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.formula.execution.captureChanges
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.ConfigurationCursor
import com.typewritermc.formula.values.ConfigurationRequirements
import com.typewritermc.formula.values.Evaluate
import com.typewritermc.formula.values.EvaluateConfiguration
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.asked
import com.typewritermc.formula.values.storedAt
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.stored.Changes
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.FunctionTypeUse
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import java.time.Clock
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
 * context parameter the record of its type from the scope's context, such as the `event`. What it rolls comes from the
 * event or chain the scope is of. Nothing stored reads as null.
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
        return reads.run { values, facts ->
            with(values) {
                val field =
                    when (scope) {
                        is ConfigurationRoot -> scope.field(path, facts)
                        is Values<*> -> entryField(scope.locationOf(path), scope.resource.resource.value)
                    } ?: return@run null
                val entry =
                    when (scope) {
                        is Values<*> -> scope
                        is ConfigurationRoot -> scope.entry
                    }
                field.evaluate(facts, { now }, entry.run(), invocation, entry?.resource?.path ?: InstancePath()) { parameter, environment ->
                    val current = entry ?: throw FormulaReadException("No entry supplies ${parameter.name}.")
                    current.contextValue(parameter, environment)
                }
            }
        }
    }

    override suspend fun has(
        scope: RecordRoot,
        path: ValuePath,
    ): Boolean = reads.run { values, _ -> with(values) { scope.stored(path) }?.isEmpty() == false }

    override suspend fun items(
        scope: RecordRoot,
        path: ValuePath,
    ): List<ItemId> =
        reads.run { values, _ ->
            when (val stored = with(values) { scope.stored(path) }?.unwrapped()) {
                is DataValue.ListValueWrapper -> stored.value.items.map { it.id }
                is DataValue.SetValueWrapper -> stored.value.items.map { it.id }
                is DataValue.MapValueWrapper -> stored.value.rows.map { it.id }
                else -> emptyList()
            }
        }
}

/**
 * The value at [at] in the applied publication, read through [facts] for what is kept: null when nothing is stored there,
 * a plain value as stored, a `Var` as its value through [Evaluate], each context parameter its formula declares given by
 * [contextOf] and what reads the clock evaluated at the [EngineTime]. The answer is kept, so what rolls does so once. A
 * formula with problems or a failed evaluation throws [FormulaReadException], naming [owner].
 */
context(values: QueryReads<EngineState>)
internal fun valueAt(
    at: ValueLocation,
    facts: QueryReads<EngineState>,
    owner: String,
    instance: InstancePath = InstancePath(),
    contextOf: (FunctionParameterUse, SourceEvaluationEnvironment) -> Any?,
): Any? = entryField(at, owner)?.evaluate(facts, { facts.read(EngineTime) }, FormulaRun.Once, instance = instance, contextOf = contextOf)

/**
 * What a formula reads that is asked of someone rather than by a chain, such as a book's condition or an audience's
 * criterion: that [protagonist], when there is one, this engine, and what [more] gives for any other parameter, already
 * as a formula takes it. [owner] names what the formula belongs to.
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
                ENGINE -> values.read(ThisEngine)
                else -> null
            }
        known?.let { bindingOf(parameter.type).toValueAny(it, environment) }
            ?: more(parameter)
            ?: throw FormulaReadException("The formula of $owner reads ${parameter.name}, which it does not have.")
    }

context(values: QueryReads<EngineState>)
private fun entryField(
    at: ValueLocation,
    owner: String,
): FieldRead? {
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

/** The selected source, the requested result type and, for a configuration, the remaining sources. */
internal class FieldRead(
    private val at: ValueLocation,
    private val declared: TypeUse,
    private val owner: String,
    private val cursor: ConfigurationCursor? = null,
    private val defaultsOf: NamedTypeUse? = null,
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
        val site = facts.read(FormulasOf(at.resource, defaultsOf)).firstOrNull { it.holder == at }
        val checked = site?.let { facts.read(CheckFormula(it.at, defaultsOf)) }
        val environment = SourceEvaluationEnvironment(values, time = time, place = at, run = run)
        if (site?.changes == true) return changes(site.expected.context, checked, environment, instance, contextOf)
        val context = inputs(facts, site, checked).associate { it.name to contextOf(it, environment) }
        val evaluated =
            asked(time, run) { now, rolled ->
                if (cursor == null) {
                    Evaluate(at, context, now = now, run = rolled)
                } else {
                    EvaluateConfiguration(cursor, context, now, rolled)
                }
            }
        val result =
            if (invocation != null && evaluated is Evaluation.Value) {
                val function = evaluated.value as? FunctionValue ?: throw FormulaReadException("$owner has no callable value at $at.")
                invocation.call(function, environment)
            } else {
                evaluated
            }
        return native(result, signature?.result ?: type, environment, checked)
    }

    private fun inputs(
        facts: QueryReads<EngineState>,
        site: FormulaSite?,
        checked: CheckedFormula?,
    ): Collection<FunctionParameterUse> {
        if (cursor != null) return facts.read(ConfigurationRequirements(cursor)).inputs
        val used = checked?.reads?.context.orEmpty()
        return site
            ?.expected
            ?.context
            .orEmpty()
            .filter { it.name == PROTAGONIST || it.name in used }
    }

    /** Capture inputs now. The stored transaction evaluates the changes when the chain completes. */
    context(values: QueryReads<EngineState>)
    private fun changes(
        slots: List<FunctionParameterUse>,
        checked: CheckedFormula?,
        environment: SourceEvaluationEnvironment,
        instance: InstancePath,
        contextOf: (FunctionParameterUse, SourceEvaluationEnvironment) -> Any?,
    ): Changes {
        if (checked?.problems?.isEmpty() != true) throw FormulaReadException("Invalid changes at $at: ${checked?.problems}")
        return captureChanges(at, slots, { bindingOf(it) }, instance) { slot, codec ->
            codec.fromValueAny(contextOf(slot, environment), environment)
        }
    }

    context(values: QueryReads<EngineState>)
    private fun native(
        result: Evaluation<Any?>,
        type: TypeUse,
        environment: SourceEvaluationEnvironment,
        checked: CheckedFormula?,
    ): Any? =
        when (result) {
            is Evaluation.Value -> {
                result.value?.let { bindingOf(type).fromValueAny(environment.force(it), environment) }
            }

            is Evaluation.Failed -> {
                throw FormulaReadException("$owner failed to read ${result.at}: ${result.reason}.", reason = result.reason)
            }

            Evaluation.NotEvaluated -> {
                val problems = checked?.problems.orEmpty().joinToString { it.message }
                throw FormulaReadException("The formula of $owner at ${at.path} has problems: $problems.")
            }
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
    val id = if (this is Triggered) context.get(ChainSeed::class)?.chain else this?.context?.get(OccurrenceId::class)?.seed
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
 * The evaluation value [parameter] takes for this scope: its subject as `protagonist`, any other the record of its type
 * in the scope's context.
 */
context(reads: QueryReads<EngineState>)
private fun Values<*>.contextValue(
    parameter: FunctionParameterUse,
    environment: SourceEvaluationEnvironment,
): Any? {
    val binding = bindingOf(parameter.type)
    val value =
        if (parameter.name == PROTAGONIST) {
            when (val subject = subject) {
                is Protagonist -> subject
                is Session -> subject.protagonist
                else -> null
            }
        } else {
            context.all.firstOrNull { record -> binding.nativeClass?.isInstance(record) == true }
        } ?: throw FormulaReadException("${resource.resource.value} reads ${parameter.name}, which this run does not have.")
    return binding.toValueAny(value, environment)
}

/** The context parameter a formula reads the protagonist it runs for through. */
internal const val PROTAGONIST = "protagonist"

/** The context parameter a formula reads the engine it runs on through. */
private const val ENGINE = "engine"
