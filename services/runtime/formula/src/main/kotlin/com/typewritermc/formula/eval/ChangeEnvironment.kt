package com.typewritermc.formula.eval

import com.typewritermc.discovery.ReportedAnswer
import com.typewritermc.discovery.ReportedKey
import com.typewritermc.formula.check.CheckedChanges
import com.typewritermc.formula.check.ReadAs
import com.typewritermc.formula.execution.StoredFields
import com.typewritermc.identity.Engine
import com.typewritermc.identity.InstancePath
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Settable
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import kotlin.random.Random
import kotlin.time.Instant

class VariableBinding(
    val address: Settable<Any>,
    val toFormula: (Any) -> Any? = { it },
    val toNative: (Any) -> Any = { it },
    val default: () -> Any?,
)

/** One field of a thing. The row at [address] keeps every field of it that was written, and [id] is this one. */
class FieldBinding(
    val address: Settable<Any>,
    private val id: String,
    private val toFormula: (DataValue) -> Any?,
    private val toStored: (Any?) -> DataValue,
    private val default: () -> Any?,
) {
    /** What is stored in this field of [row], or null when it was never written. */
    fun storedIn(row: Any?): DataValue? = (row as StoredFields?)?.values?.get(id)

    /** Whether nothing is in this field of [row]: it was never written, or it was emptied since. */
    fun isEmpty(row: Any?): Boolean = storedIn(row).let { it == null || it == DataValue.NULL }

    fun read(row: Any?): Any? = storedIn(row)?.let { return toFormula(it) } ?: default()

    /** [row] with [value] in this field. Every other field stays as it is. */
    fun write(
        row: Any?,
        value: Any?,
    ): StoredFields = StoredFields((row as StoredFields?)?.values.orEmpty() + (id to toStored(value)))
}

/**
 * Finds the row of a variable while changes run: of the keys written before its dot, and of where the changes run for every
 * other key. Null for a resource changes cannot write.
 */
fun interface VariableRows {
    fun row(
        variable: ResourceId,
        keys: Map<String, Any?>,
    ): VariableBinding?

    /** These rows as what runs in the copies of [path] means them. */
    fun at(path: InstancePath): VariableRows = this

    /** The field called [name] of [thing], or null when that is one of its keys. */
    fun field(
        variable: ResourceId,
        thing: Any,
        name: String,
    ): FieldBinding? = null

    /** Makes a new thing of [variable] with these [keys] and [fields], and gives it. [origin] is where that is written. */
    fun make(
        variable: ResourceId,
        keys: Map<String, Any?>,
        fields: Map<String, Any?>,
        origin: String,
    ): Any? = error("Nothing is made here.")

    /** Ends [thing] of [variable] with everything that goes with it. */
    fun drop(
        variable: ResourceId,
        thing: Any,
    ): Unit = error("Nothing is dropped here.")
}

/** Whether changes do not work this out themselves, since it came with them from the server that ran the entry. */
private val ReadAs?.isTaken: Boolean get() = this == ReadAs.CURRENT || this == ReadAs.OVERRIDDEN

/** The transaction owns mutations; every read uses the environment refreshed after the previous assignment. */
internal class ChangeEnvironment(
    private val transaction: GuardedTransaction,
    private val variables: VariableRows,
    private val base: () -> EvaluationEnvironment,
    private val changed: () -> Unit,
) : EvaluationEnvironment {
    override fun fieldOf(
        resource: ResourceId,
        field: String,
    ): Any? = base().fieldOf(resource, field)

    override fun fact(
        about: ReportedKey,
        value: Any,
        engine: Engine,
    ): ReportedAnswer? = base().fact(about, value, engine)

    override fun binding(type: TypeUse) = base().binding(type)

    override fun construct(
        type: TypeUse,
        fields: Map<String, Any?>,
    ): Any? = base().construct(type, fields)

    override fun isA(
        value: Any?,
        type: TypeUse,
    ) = base().isA(value, type)

    override fun display(value: Any?) = base().display(value)

    override fun pathOf(resource: ResourceId) = base().pathOf(resource)

    override val path: InstancePath get() = base().path

    override fun at(path: InstancePath) = ChangeEnvironment(transaction, variables.at(path), { base().at(path) }, changed)

    override fun everyUse(
        book: ResourceId,
        from: ResourceId,
    ): List<Any?> = base().everyUse(book, from)

    override val now: Instant get() = base().now

    /** One stream for the whole write, so no two rolls in it draw the same number. */
    override val random: Random get() = transaction.random

    override fun ensureCurrent() = base().ensureCurrent()

    override fun resolve(value: Any?): Any? = base().resolve(value)

    override fun force(value: Any?): Any? = base().force(value)

    override fun fail(message: String): Nothing = base().fail(message)

    override fun exported(
        resource: ResourceId,
        keys: Map<String, Any?>,
        asked: ReadAs?,
    ): Any? {
        if (asked.isTaken) return base().exported(resource, keys, asked)
        val variable = variables.row(resource, keys) ?: return base().exported(resource, keys)
        return transaction.read(variable.address)?.let(variable.toFormula) ?: variable.default()
    }

    override fun partOf(
        variable: ResourceId,
        thing: Any,
        name: String,
        asked: ReadAs?,
    ): Any? {
        if (asked.isTaken) return base().partOf(variable, thing, name, asked)
        val field = variables.field(variable, thing, name) ?: return base().partOf(variable, thing, name)
        return field.read(transaction.read(field.address))
    }

    override fun everyRow(
        variable: ResourceId,
        keys: Map<String, Any?>,
        value: Any?,
    ): List<Any?> = base().everyRow(variable, keys, value)

    /** Changes one field and leaves the others, so two changes of one thing both count, also when they come at once. */
    fun assign(
        target: ResourceId,
        thing: Any,
        name: String,
        onlyIfAbsent: Boolean,
        value: () -> Any?,
    ) {
        val field = checkNotNull(variables.field(target, thing, name)) { "The checker allows a change only of a field." }
        if (onlyIfAbsent && !field.isEmpty(transaction.read(field.address))) return
        val next = value()
        transaction.set(field.address, field.write(transaction.read(field.address), next))
        changed()
    }

    fun assign(
        target: ResourceId,
        keys: Map<String, Any?>,
        onlyIfAbsent: Boolean,
        value: () -> Any?,
    ) {
        val variable = checkNotNull(variables.row(target, keys)) { "The checker allows a change only of a variable." }
        val address = variable.address
        if (onlyIfAbsent && transaction.read(address) != null) return
        val next = value()
        if (next == null) transaction.clear(address) else transaction.set(address, variable.toNative(next))
        changed()
    }

    fun make(
        variable: ResourceId,
        keys: Map<String, Any?>,
        fields: Map<String, Any?>,
        origin: String,
    ): Any? = variables.make(variable, keys, fields, origin).also { changed() }

    fun drop(
        variable: ResourceId,
        thing: Any,
    ) {
        variables.drop(variable, thing)
        changed()
    }

    fun guard(
        condition: Boolean,
        reason: () -> String?,
    ) {
        if (!condition) transaction.require(false, reason())
    }
}

/** Makes these changes and gives every local their top level knew, none when they are refused. */
fun CheckedChanges.applyChanges(
    transaction: GuardedTransaction,
    variables: VariableRows,
    base: () -> EvaluationEnvironment,
    locals: Map<String, Any?>,
    at: ValueLocation,
    changed: () -> Unit = {},
): Map<String, Any?> {
    check(problems.isEmpty()) { problems.joinToString { it.message } }
    when (val result = with(ChangeEnvironment(transaction, variables, base, changed)) { formula.tree.evaluateLocals(locals, at) }) {
        is Evaluation.Value -> return result.value
        is Evaluation.Failed -> transaction.require(false, result.reason.toString())
        Evaluation.NotEvaluated -> transaction.require(false, "Changes could not be evaluated")
    }
    return emptyMap()
}
