package com.typewritermc.formula.eval

import com.typewritermc.formula.check.Assign
import com.typewritermc.formula.check.CheckedChanges
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Settable
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.ValueLocation

class VariableBinding(
    val address: Settable<Any>,
    val default: () -> Any?,
)

/** The transaction owns all mutable state, so later expressions see previous lines and retries start fresh. */
internal class ChangeEnvironment(
    private val transaction: GuardedTransaction,
    private val variables: Map<ResourceId, VariableBinding>,
    base: EvaluationEnvironment,
    private val readExport: (ResourceId) -> Any?,
    private val changed: () -> Unit,
) : EvaluationEnvironment by base {
    override fun exported(resource: ResourceId): Any? {
        val variable = variables[resource] ?: return readExport(resource)
        return transaction.read(variable.address) ?: variable.default()
    }

    fun assign(
        node: Assign,
        value: () -> Any?,
    ) {
        val address = variables.getValue(node.target).address
        if (node.onlyIfAbsent && transaction.read(address) != null) return
        val next = value()
        if (next == null) transaction.clear(address) else transaction.set(address, next)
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
    base: EvaluationEnvironment,
    locals: Map<String, Any?>,
    at: ValueLocation,
    readExport: (ResourceId) -> Any? = base::exported,
    changed: () -> Unit = {},
) {
    check(problems.isEmpty()) { problems.joinToString { it.message } }
    when (val result = with(ChangeEnvironment(transaction, variables, base, readExport, changed)) { formula.tree.evaluate(locals, at) }) {
        is Evaluation.Value -> Unit
        is Evaluation.Failed -> transaction.require(false, result.reason.toString())
        Evaluation.NotEvaluated -> transaction.require(false, "Changes could not be evaluated")
    }
}
