package com.typewritermc.realm.formula

import com.typewritermc.discovery.ReportedAnswer
import com.typewritermc.discovery.ReportedKey
import com.typewritermc.formula.check.CheckedExpression
import com.typewritermc.formula.check.EngineSlot
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.eval.EvaluationEnvironment
import com.typewritermc.formula.eval.NoAnswerYet
import com.typewritermc.formula.eval.evaluate
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.identity.EngineId
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.serversOn
import com.typewritermc.realm.authoring.storedCodec
import com.typewritermc.types.toValueAny
import com.typewritermc.types.use
import skirout.editor.v1.checking.ServerFact

/**
 * Whether content gets to a value on a server, given the [ways] it can: the conditions that all have to hold for each. A
 * condition that is null is one only running the formula tells.
 */
internal class Reached(
    private val ways: List<List<CheckedExpression?>>,
) {
    /** Whether the value is used on [engine], or null when what the servers reported does not tell. */
    context(reads: RealmReads)
    fun on(engine: String): Boolean? {
        val known = ways.map { allHold(it, engine) }
        return if (true in known) true else false.takeUnless { null in known }
    }

    context(reads: RealmReads)
    private fun allHold(
        conditions: List<CheckedExpression?>,
        engine: String,
    ): Boolean? {
        var known = true
        for (condition in conditions) {
            when (condition?.let { holds(it, engine) }) {
                false -> return false
                null -> known = false
                true -> Unit
            }
        }
        return true.takeIf { known }
    }
}

/**
 * Whether [condition], which reads nothing but what servers reported, holds on [engine] by its last report. It is null when
 * that server never reported what the condition asks, and when the condition fails there.
 */
context(reads: RealmReads)
private fun holds(
    condition: CheckedExpression,
    engine: String,
): Boolean? {
    val environment = Reports(SourceEvaluationEnvironment(reads), reads)
    val here = environment.binding(EngineDefinition.id.use()).toValueAny(Engine(EngineId(engine)), environment)
    try {
        val answer = with(environment) { condition.evaluate(mapOf(EngineSlot.Local.slot to here), REALM_SUBJECT) }
        return (answer as? Evaluation.Value)?.value as? Boolean
    } catch (_: NoAnswerYet) {
        return null
    }
}

/**
 * Answers what servers reported from what the realm knows of them, which a formula in content cannot ask by itself. It asks
 * as a finding does, so what a condition relied on is part of the evidence of that finding.
 */
private class Reports(
    source: SourceEvaluationEnvironment,
    private val reads: RealmReads,
) : EvaluationEnvironment by source {
    override fun fact(
        about: ReportedKey,
        value: Any,
        engine: Engine,
    ): ReportedAnswer? =
        with(reads) {
            val answers = reads.read(serversOn(about, value)).orEmpty()
            when (val says = answers.firstOrNull { it.engine == engine.id.value }?.says) {
                is ServerFact.FactsWrapper -> ReportedAnswer(storedCodec.decode(about.fact, says.value))
                ServerFact.MISSING -> ReportedAnswer(null)
                else -> throw NoAnswerYet("The server ${engine.id.value} did not report on this ${about.label}.")
            }
        }
}
