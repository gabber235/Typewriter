package com.typewritermc.engine.values

import com.typewritermc.authoring.append
import com.typewritermc.authoring.of
import com.typewritermc.events.ResourceReader
import com.typewritermc.events.Values
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.execution.captureChanges
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.Evaluate
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.isVar
import com.typewritermc.formula.values.storedAt
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.fromValueAny
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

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
 * context parameter the record of its type from the scope's context, such as the `event`. Nothing stored reads as null.
 * A formula with problems or a failed evaluation throws [FormulaReadException], which fails the handler or derive.
 */
class EntryValueReader(
    private val reads: EntryReads,
) : ResourceReader {
    override suspend fun read(
        scope: Values<*>,
        path: ValuePath,
    ): Any? =
        reads.run { values, facts ->
            with(values) {
                valueAt(
                    scope.locationOf(path),
                    facts,
                    scope.resource.resource.value,
                    scope.resource.path,
                ) { parameter, environment -> scope.contextValue(parameter, environment) }
            }
        }

    override suspend fun has(
        scope: Values<*>,
        path: ValuePath,
    ): Boolean = reads.run { values, _ -> values.read(StoredAt(scope.locationOf(path)))?.second?.isEmpty() == false }

    override suspend fun items(
        scope: Values<*>,
        path: ValuePath,
    ): List<ItemId> =
        reads.run { values, _ ->
            when (val stored = values.read(StoredAt(scope.locationOf(path)))?.second?.unwrapped()) {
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
 * [contextOf]. A formula with problems or a failed evaluation throws [FormulaReadException], naming [owner].
 */
context(values: QueryReads<EngineState>)
internal fun valueAt(
    at: ValueLocation,
    facts: QueryReads<EngineState>,
    owner: String,
    instance: InstancePath = InstancePath(),
    contextOf: (FunctionParameterUse, SourceEvaluationEnvironment) -> Any?,
): Any? {
    val (declared, stored) = values.read(StoredAt(at)) ?: return null
    if (stored.isEmpty()) return null
    val site = facts.read(FormulasOf(at.resource)).firstOrNull { it.holder == at }
    val checked = site?.let { facts.read(CheckFormula(it.at)) }
    if (site?.changes == true) {
        if (checked?.problems?.isEmpty() != true) throw FormulaReadException("Invalid changes at $at: ${checked?.problems}")
        val environment = SourceEvaluationEnvironment(values)
        return captureChanges(at, site.expected.context, "require" in checked.reads.providers, { bindingOf(it) }, instance) { slot, codec ->
            codec.fromValueAny(contextOf(slot, environment), environment)
        }
    }
    val environment = SourceEvaluationEnvironment(values)
    val context =
        site
            ?.expected
            ?.context
            .orEmpty()
            .filter { it.name == PROTAGONIST || it.name in checked?.reads?.context.orEmpty() }
            .associate { it.name to contextOf(it, environment) }
    return when (val result = values.read(Evaluate(at, context))) {
        is Evaluation.Value -> {
            val held = if (declared.isVar()) (declared as TypeUse.NamedWrapper).value.arguments.first() else declared
            bindingOf(held).fromValueAny(environment.force(result.value), environment)
        }

        is Evaluation.Failed -> {
            throw FormulaReadException("$owner failed to read ${at.path}: ${result.reason}.")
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

private fun Values<*>.locationOf(path: ValuePath): ValueLocation = ValueLocation.of(resource.resource.toSkir()).append(path)

private fun DataValue.isEmpty(): Boolean = this == DataValue.UNFILLED || this == DataValue.NULL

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
private const val PROTAGONIST = "protagonist"
