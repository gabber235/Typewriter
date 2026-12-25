package com.typewritermc.formula.values

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.formula.Formula
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.Var
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.execution.ExecutionValues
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
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Instant

val ValueQueriesTest by testSuite {
    val smith = ResourceId(value = "smith")
    val smithMood = ValueLocation.of(smith).field("mood")

    test("a source of records that is not the realm evaluates a computed value of its records") {
        val source = RecordSource(mapOf(smith to sourceRecord(smithUse, Smith("Old Smith", Var.Computed(Formula("2 + 3"))))))

        TrackedGraph(source).read(Evaluate(smithMood)) shouldBe Evaluation.Value(5)
    }

    test("a formula whose context its source cannot fill evaluates with the context values a reader gives, apart per value") {
        val chained = ResourceId(value = "chained")
        val at = ValueLocation.of(chained).field("chained")
        val source = RecordSource(mapOf(chained to sourceRecord(ChainedDefinition.id.use(), Chained(Var.Computed(Formula("chain + 1"))))))
        val values =
            GraphWork.counted(record = {}) { work ->
                val reads = source.values(TrackedGraph<ValueSource>(source).pin(work))
                ExecutionValues(
                    source.records,
                    source.exports,
                    reads.catalog,
                    reads.bindings,
                    reads.functions,
                    reads.typeNames,
                    reads.typeExtensions,
                )
            }

        val observed = values.observe(at, mapOf("chain" to 4))
        observed.value shouldBe 5
        checkNotNull(values.replay(observed.evidence)).value shouldBe 5
        values.read(at, mapOf("chain" to 9)) shouldBe 10
        shouldThrow<IllegalStateException> { values.read(at) }
    }

    test("a formula that reads the clock has an answer only at a time, and one that does not is never asked for one") {
        val source =
            RecordSource(
                mapOf(
                    smith to
                        sourceRecord(
                            smithUse,
                            Smith("Smith", Var.Computed(Formula("(now - (now - 5.seconds)) / 1.seconds >= 5.0 ? 5 : 0"))),
                        ),
                ),
            )
        val still = RecordSource(mapOf(smith to sourceRecord(smithUse, Smith("Smith", Var.Computed(Formula("2 + 3"))))))
        val time = Instant.fromEpochMilliseconds(5_000)

        TrackedGraph(source).read(Evaluate(smithMood)) shouldBe Evaluation.Failed(smithMood, FormulaFailure.NoTime)
        GraphWork.counted(record = {}) { work ->
            with(TrackedGraph<ValueSource>(source).pin(work)) { evaluated(smithMood, time = { time }) } shouldBe Evaluation.Value(5)
            with(TrackedGraph<ValueSource>(still).pin(work)) { evaluated(smithMood, time = { error("Asked for a time.") }) } shouldBe
                Evaluation.Value(5)
        }
    }
}
