package com.typewritermc.realm.authoring

import com.typewritermc.authoring.of
import com.typewritermc.formula.graph.GraphLimits
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.graph.UntrackedEnvironment
import com.typewritermc.realm.checking.nameFinding
import com.typewritermc.realm.checking.rename
import com.typewritermc.realm.checking.renumber
import com.typewritermc.realm.checking.rerunCatalog
import com.typewritermc.realm.publication.PUBLICATION_PAGE_ID
import com.typewritermc.realm.publication.PublicationFixture
import com.typewritermc.realm.routes.authoringRoutes
import com.typewritermc.realm.routes.state
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.settle
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

val RealmGraphTelemetryTest by testSuite {
    val first = ResourceId(value = "first")

    test("results the memo limit forgets are counted under the operation whose reads went past it") {
        val harness = TelemetryTestHarness.create()
        val telemetry = RealmGraphTelemetry(harness.telemetry)
        val graph = TrackedGraph(1, GraphLimits(maxMemos = 1))
        GraphWork.counted({ telemetry.record(GraphOperation.CHECK_PASS, it) }) { work ->
            listOf(Plus(1), Plus(2)).forEach { graph.pin(work).read(it) }
        }
        harness.counts(GRAPH_WORK, listOf("realm.operation", "graph.work"))[listOf("checks.pass", "evicted")] shouldBe 1L
    }

    test("graph work counts each kind of query apart, so check passes say how many checks they ran") {
        RealmFixture.of(rerunCatalog(), mapOf(first to record(name = "bad"))).use { realm ->
            val checkRuns = listOf("checks.pass", "CheckRun", "computed")
            realm.checks
            realm.settle()
            realm.telemetry.counts(GRAPH_WORK, listOf("realm.operation", "query.kind", "graph.work"))[checkRuns] shouldBe 4L

            realm.commitChecked(rename(first, "valid"))
            realm.commitChecked(renumber(first))
            realm.telemetry.counts(GRAPH_WORK, listOf("realm.operation", "query.kind", "graph.work"))[checkRuns] shouldBe 5L
        }
    }

    test("every commit, check pass and state reply records its graph work under its own operation on one counter") {
        RealmFixture.of(rerunCatalog(), mapOf(first to record(name = "bad"))).use { realm ->
            val generation = realm.views.read { it.catalog.generation }
            // Judging this set reads what a name means, which no check reads, so every reply judges it on the graph.
            realm.findings = { listOf(nameFinding(generation, ValueLocation.of(first))) }
            realm.settle()
            realm.authoringRoutes(realm.findings).use { wire -> wire.state(generation) }
            realm.commitChecked(rename(first, "valid"))

            val recorded = realm.telemetry.counts("typewriter.realm.graph_work", "realm.operation")
            recorded.keys shouldBe setOf("view.install", "commit.bind", "commit.reply", "checks.pass", "state.reply")
            recorded.filterValues { it <= 0 }.keys.shouldBeEmpty()
        }
    }

    test("a release records the graph work of evaluating its capture and judging its findings") {
        val publication = PublicationFixture()
        try {
            val generation = publication.views.read { it.catalog.generation }
            publication.findings = listOf(nameFinding(generation, ValueLocation.of(PUBLICATION_PAGE_ID)))
            publication.release()

            val recorded = publication.telemetry.counts("typewriter.realm.graph_work", "realm.operation")
            recorded.keys shouldBe setOf("capture.evaluation", "release.judgement")
            recorded.filterValues { it <= 0 }.keys.shouldBeEmpty()
        } finally {
            publication.close()
        }
    }
}

private const val GRAPH_WORK = "typewriter.realm.graph_work"

/** The environment plus [amount]: a query of its own per amount, so two amounts are two memos. */
private data class Plus(
    val amount: Int,
) : Query<Int, Int> {
    @OptIn(UntrackedEnvironment::class)
    context(reads: QueryReads<Int>)
    override fun compute(): Int = reads.environment + amount
}
