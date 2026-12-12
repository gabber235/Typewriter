package com.typewritermc.formula.values

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.testing.Chained
import com.typewritermc.formula.testing.ChainedDefinition
import com.typewritermc.formula.testing.RecordSource
import com.typewritermc.formula.testing.Smith
import com.typewritermc.formula.testing.read
import com.typewritermc.formula.testing.smithUse
import com.typewritermc.formula.testing.sourceRecord
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

val ValueQueriesTest by testSuite {
    val smith = ResourceId(value = "smith")
    val anvil = ResourceId(value = "anvil")
    val smithMood = ValueLocation.of(smith).field("mood")
    val anvilMood = ValueLocation.of(anvil).field("mood")

    test("a source of records that is not the realm evaluates a computed value of its records") {
        val source = RecordSource(mapOf(smith to sourceRecord(smithUse, Smith("Old Smith", Var.Computed(Formula("2 + 3"))))))

        TrackedGraph(source).read(Evaluate(smithMood)) shouldBe Evaluation.Value(5)
    }

    test("an edit to one record's formula changes what it evaluates to and reruns no evaluation of another record") {
        val before = RecordSource(mapOf(smith to sourceRecord(smithUse, Smith("Old Smith", Var.Computed(Formula("2 + 3")))), anvil to sourceRecord(smithUse, Smith("Anvil", Var.Computed(Formula("1"))))))
        val after = before.copy(records = before.records + (smith to sourceRecord(smithUse, Smith("Old Smith", Var.Computed(Formula("2 + 5"))))))
        val graph = TrackedGraph(before)
        graph.read(Evaluate(smithMood))
        graph.read(Evaluate(anvilMood))

        graph.advance(after, valueChanges(smith, before.records[smith], after.records[smith]).toSet())
        val work = GraphWork(listKeys = true)
        val reads = graph.pin(work)

        reads.read(Evaluate(smithMood)) shouldBe Evaluation.Value(7)
        reads.read(Evaluate(anvilMood)) shouldBe Evaluation.Value(1)
        work.recomputed() shouldContain Evaluate(smithMood)
        work.recomputed() shouldNotContain Evaluate(anvilMood)
    }

    test("a formula whose context its source cannot fill evaluates with the context values a reader gives, apart per value") {
        val chained = ResourceId(value = "chained")
        val at = ValueLocation.of(chained).field("chained")
        val source = RecordSource(mapOf(chained to sourceRecord(ChainedDefinition.id.use(), Chained(Var.Computed(Formula("chain + 1"))))))
        val graph = TrackedGraph(source)

        graph.read(Evaluate(at, mapOf("chain" to 4))) shouldBe Evaluation.Value(5)
        graph.read(Evaluate(at, mapOf("chain" to 9))) shouldBe Evaluation.Value(10)
        graph.read(Evaluate(at)) shouldBe Evaluation.NotEvaluated
    }
}
