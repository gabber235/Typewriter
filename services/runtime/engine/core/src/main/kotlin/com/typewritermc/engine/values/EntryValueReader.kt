package com.typewritermc.engine.values

import com.typewritermc.authoring.append
import com.typewritermc.authoring.of
import com.typewritermc.events.EntryReader
import com.typewritermc.events.EntryScope
import com.typewritermc.formula.eval.Evaluation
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
 * read gives and [facts] for what is worth keeping however the read is made, such as each formula's check. A derive
 * reads both through its own running query, so each is a tracked read of it; a handler reads values inline, keeping
 * nothing, and facts pinned, so a publication checks each formula once. [run] retries the block at the newest revision
 * when a newer one overtook it.
 */
interface EntryReads {
    fun <T> run(block: (values: QueryReads<EngineState>, facts: QueryReads<EngineState>) -> T): T
}

/** Reads through [reads], the running query of a derive, so every value it reads reruns it when it changes. */
fun tracked(reads: QueryReads<EngineState>): EntryReads =
    object : EntryReads {
        override fun <T> run(block: (QueryReads<EngineState>, QueryReads<EngineState>) -> T): T = block(reads, reads)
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
) : EntryReader {
    override fun read(
        scope: EntryScope<*>,
        path: ValuePath,
    ): Any? =
        reads.run { values, facts ->
            val at = scope.locationOf(path)
            val (declared, stored) = values.read(StoredAt(at)) ?: return@run null
            if (stored.isEmpty()) return@run null
            val site = facts.read(FormulasOf(at.resource)).firstOrNull { it.holder == at }
            val checked = site?.let { facts.read(CheckFormula(it.at)) }
            val environment = SourceEvaluationEnvironment(values)
            val context =
                site
                    ?.expected
                    ?.context
                    .orEmpty()
                    .associate { it.name to with(values) { scope.contextValue(it, environment) } }
            when (val result = values.read(Evaluate(at, context))) {
                is Evaluation.Value -> {
                    val held = if (declared.isVar()) (declared as TypeUse.NamedWrapper).value.arguments.first() else declared
                    with(values) { bindingOf(held) }.fromValueAny(environment.force(result.value), environment)
                }

                is Evaluation.Failed -> {
                    throw FormulaReadException("${scope.entry.name} failed to read ${at.path}: ${result.reason}.")
                }

                Evaluation.NotEvaluated -> {
                    val problems = checked?.problems.orEmpty().joinToString { it.message }
                    throw FormulaReadException("The formula of ${scope.entry.name} at ${at.path} has problems: $problems.")
                }
            }
        }

    override fun has(
        scope: EntryScope<*>,
        path: ValuePath,
    ): Boolean = reads.run { values, _ -> values.read(StoredAt(scope.locationOf(path)))?.second?.isEmpty() == false }

    override fun items(
        scope: EntryScope<*>,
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

private fun EntryScope<*>.locationOf(path: ValuePath): ValueLocation = ValueLocation.of(resource.toSkir()).append(path)

private fun DataValue.isEmpty(): Boolean = this == DataValue.UNFILLED || this == DataValue.NULL

private tailrec fun DataValue.unwrapped(): DataValue = if (this is DataValue.NamedWrapper) value.payload.unwrapped() else this

/** The binding of [type] in the applied publication's catalog. */
context(reads: QueryReads<EngineState>)
private fun bindingOf(type: TypeUse) =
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
private fun EntryScope<*>.contextValue(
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
        } ?: throw FormulaReadException("${entry.name} reads ${parameter.name}, which this run does not have.")
    return binding.toValueAny(value, environment)
}

/** The context parameter a formula reads the protagonist it runs for through. */
private const val PROTAGONIST = "protagonist"
