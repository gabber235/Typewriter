package com.typewritermc.loader.rollout

import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.rollout.testing.ASSIGNMENT_HOST
import com.typewritermc.loader.rollout.testing.Backend
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.time.Duration.Companion.seconds

val BackendArtifactHostAssignmentSourceTest by testSuite {
    test("a ready host registers before it watches and then receives its Realm assignment") {
        runTest {
            Backend().use { backend ->
                val assignment =
                    backend
                        .source(ready = true)
                        .assignments()
                        .first()
                        .execution

                backend.events shouldContainExactly listOf("register", "watch")
                assignment.revision shouldBe ExecutionRevision(ASSIGNMENT_HOST, 1)
                assignment.assignment?.roles shouldBe setOf(RuntimePlacement.REALM, RuntimePlacement.PANEL_ENGINE)
            }
        }
    }

    test("a failed registration is retried before the host watches") {
        runTest {
            Backend(failedRegistrations = 1).use { backend ->
                backend.source(ready = true).assignments().first()

                backend.events shouldContainExactly listOf("register", "register", "watch")
            }
        }
    }

    test("a change whose message got lost still reaches the host, without registering it again") {
        runTest {
            Backend().use { backend ->
                val revisions =
                    backend
                        .source(ready = true)
                        .assignments()
                        .map { it.execution.revision?.value }
                        .onEach { backend.topologyRevision = 2 }
                        .take(2)
                        .toList()

                revisions shouldContainExactly listOf(1L, 2L)
                backend.events shouldContainExactly listOf("register", "watch", "watch")
            }
        }
    }

    test("a host that is not ready registers nothing and emits no assignment") {
        runTest {
            Backend().use { backend ->
                withTimeoutOrNull(10.seconds) { backend.source(ready = false).assignments().first() }.shouldBeNull()

                backend.events.shouldBeEmpty()
            }
        }
    }
}
