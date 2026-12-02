package com.typewritermc.realm.edit

import com.typewritermc.realm.authoring.GraphOperation
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.ints.shouldBeGreaterThan
import io.kotest.matchers.longs.shouldBeLessThanOrEqual
import skirout.kernel.v1.resource_id.ResourceId

// A read of the current view that a commit overtakes reads once more, through the view's fork, which no commit makes
// stale; so a read, a proposal and a save judgement finish in at most twice the work they take on a quiet realm, however
// many commits land while they run.
val CommitStreamTest by testSuite {
    test("a name read, a proposal deleting a hundred children and its save judgement each finish in bounded work while commits stream in") {
        val operations = listOf(GraphOperation.PREPARATION, GraphOperation.PREVIEW_JUDGE, GraphOperation.COMMIT_JUDGE)
        val quiet = underCommitStream(children = 100, times = 3, streaming = false, block = ::readProposeAndJudge)
        val streamed = underCommitStream(children = 100, times = 40, streaming = true, block = ::readProposeAndJudge)
        println(
            "most graph work per operation: quiet ${quiet.mostWork}, under commits ${streamed.mostWork}, overtaken ${streamed.overtaken} of 40",
        )

        withClue("runs a commit overtook") { streamed.overtaken shouldBeGreaterThan 0 }
        operations.forEach { operation ->
            withClue("graph work of $operation") {
                streamed.mostWork.getValue(operation) shouldBeLessThanOrEqual 2 * quiet.mostWork.getValue(operation)
            }
        }
    }

    test("a delete staged while commits stream in is never cancelled, whether a commit lands during its reads or before the next write") {
        val staged = mutableListOf<Set<ResourceId>>()
        val streamed =
            underCommitStream(children = 100, times = 40, streaming = true) { view, parent ->
                staged += prepareDeleteThenCreate(view, parent).keys
            }

        withClue("runs a commit overtook") { streamed.overtaken shouldBeGreaterThan 0 }
        staged.forEach { resources ->
            resources shouldContain ResourceId(value = "fresh")
            resources shouldNotContain ResourceId(value = "parent")
            resources shouldNotContain ResourceId(value = "child_0")
        }
    }
}
