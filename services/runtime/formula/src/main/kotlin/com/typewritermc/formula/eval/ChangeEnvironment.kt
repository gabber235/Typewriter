package com.typewritermc.formula.eval

import com.typewritermc.discovery.ReportedAnswer
import com.typewritermc.discovery.ReportedKey
import com.typewritermc.formula.check.Assign
import com.typewritermc.formula.check.CheckedChanges
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Settable
import com.typewritermc.types.ResourceId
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

/** The transaction owns mutations; every read uses the environment refreshed after the previous assignment. */
internal class ChangeEnvironment(
    private val transaction: GuardedTransaction,
    private val variables: Map<ResourceId, VariableBinding>,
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

    override val now: Instant get() = base().now

    /** One stream for the whole write, so no two rolls in it draw the same number. */
    override val random: Random get() = transaction.random

    override fun ensureCurrent() = base().ensureCurrent()

    override fun resolve(value: Any?): Any? = base().resolve(value)

    override fun force(value: Any?): Any? = base().force(value)

    override fun fail(message: String): Nothing = base().fail(message)

    override fun exported(resource: ResourceId): Any? {
        val variable = variables[resource] ?: return base().exported(resource)
        return transaction.read(variable.address)?.let(variable.toFormula) ?: variable.default()
    }

    fun assign(
        node: Assign,
        value: () -> Any?,
    ) {
        val variable = variables.getValue(node.target)
        val address = variable.address
        if (node.onlyIfAbsent && transaction.read(address) != null) return
        val next = value()
        if (next == null) transaction.clear(address) else transaction.set(address, variable.toNative(next))
        changed()
    }

    fun guard(
        condition: Boolean,
        reason: () -> String?,
    ) {
        if (!condition) transaction.require(false, reason())
    }
}

fun CheckedChanges.applyChanges(
    transaction: GuardedTransaction,
    variables: Map<ResourceId, VariableBinding>,
    base: () -> EvaluationEnvironment,
    locals: Map<String, Any?>,
    at: ValueLocation,
    changed: () -> Unit = {},
) {
    check(problems.isEmpty()) { problems.joinToString { it.message } }
    when (val result = with(ChangeEnvironment(transaction, variables, base, changed)) { formula.tree.evaluate(locals, at) }) {
        is Evaluation.Value -> Unit
        is Evaluation.Failed -> transaction.require(false, result.reason.toString())
        Evaluation.NotEvaluated -> transaction.require(false, "Changes could not be evaluated")
    }
}
