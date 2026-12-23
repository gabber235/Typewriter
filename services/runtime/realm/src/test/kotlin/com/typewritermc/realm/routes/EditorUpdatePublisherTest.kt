package com.typewritermc.realm.routes

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.realm.publication.PublicationFixture
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.testing.FakeMessageTransport
import com.typewritermc.services.libs.communicator.transport.MessageTransport
import com.typewritermc.services.libs.communicator.transport.OutboundMessage
import com.typewritermc.services.libs.communicator.transport.TransportError
import com.typewritermc.services.libs.communicator.transport.TransportResult
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import skirout.editor.v1.authoring.AuthoringActor
import skirout.editor.v1.authoring.AuthoringChanged
import skirout.editor.v1.authoring.AuthoringCommit
import skirout.editor.v1.authoring.AuthoringCommitId
import skirout.editor.v1.authoring.SavedChange
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.principal_id.PrincipalId
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Duration.Companion.seconds

private val engine = PrincipalId(kind = "service", id = "engine")

private fun commit(
    id: String,
    vararg resources: String,
) = AuthoringCommit.partial(
    id = AuthoringCommitId(value = id),
    actor = AuthoringActor.partial(principal = engine),
    changes =
        resources.map {
            SavedChange.partial(at = ValueLocation.of(ResourceId(value = it), ValuePath.root.field("name")))
        },
)

val EditorUpdatePublisherTest by testSuite {
    test("a hint names the commits since the last one, who made them and each resource they wrote once") {
        runTest {
            val publication = PublicationFixture()
            HintConnection().use { connection ->
                val events = connection.editorUpdates(publication, backgroundScope)
                try {
                    events.committed(commit("one", "quest", "quest", "book"))
                    events.committed(commit("two", "page"))
                    events.configure(connection.address, connection.communicator)
                    connection.transport.awaitCount(1)
                    events.committed(commit("three"))
                    connection.transport.awaitCount(2)

                    connection.transport.hints().map { hint -> hint.told() to hint.more } shouldBe
                        listOf(
                            listOf("one" to listOf("quest", "book"), "two" to listOf("page")) to false,
                            listOf("three" to emptyList<String>()) to false,
                        )
                    connection.transport
                        .hints()
                        .flatMap { hint -> hint.commits.map { it.actor.principal } }
                        .toSet() shouldBe setOf(engine)
                } finally {
                    events.close()
                    publication.close()
                }
            }
        }
    }
    test("a hint stays small however much was saved, and says that it left something out") {
        runTest {
            val publication = PublicationFixture()
            HintConnection().use { connection ->
                val events = connection.editorUpdates(publication, backgroundScope)
                try {
                    repeat(1_000) { events.committed(commit("many$it", "resource$it")) }
                    events.configure(connection.address, connection.communicator)
                    connection.transport.awaitCount(1)
                    events.committed(commit("large", *Array(1_000) { "resource$it" }))
                    connection.transport.awaitCount(2)
                    events.committed(commit("small", "quest"))
                    connection.transport.awaitCount(3)

                    val hints = connection.transport.hints()
                    hints.map { it.more } shouldBe listOf(true, true, false)
                    hints.map { hint -> hint.commits.size to hint.commits.sumOf { it.resources.size } } shouldBe
                        listOf(16 to 16, 1 to 64, 1 to 1)
                } finally {
                    events.close()
                    publication.close()
                }
            }
        }
    }
    test("the hint after one that failed says that commits are missing from it") {
        runTest {
            val publication = PublicationFixture()
            HintConnection().use { connection ->
                val events = connection.editorUpdates(publication, backgroundScope)
                try {
                    events.committed(commit("lost", "quest"))
                    connection.transport.failNextPublish(TransportError.Unavailable())
                    events.configure(connection.address, connection.communicator)
                    connection.transport.awaitCount(1)
                    advanceUntilIdle()
                    events.committed(commit("told", "quest"))
                    connection.transport.awaitCount(2)

                    val hint = connection.transport.hints().last()
                    hint.told() shouldBe listOf("told" to listOf("quest"))
                    hint.more shouldBe true
                } finally {
                    events.close()
                    publication.close()
                }
            }
        }
    }
    test("configuration and commit signals publish current catalog hints") {
        runTest {
            val publication = PublicationFixture()
            HintConnection().use { connection ->
                val events = connection.editorUpdates(publication, backgroundScope)
                try {
                    events.configure(connection.address, connection.communicator)
                    connection.transport.awaitCount(1)
                    events.committed(commit("one", "quest"))
                    connection.transport.awaitCount(2)
                    connection.transport.hints().map { it.generation.value } shouldBe listOf("catalog", "catalog")
                } finally {
                    events.close()
                    publication.close()
                }
            }
        }
    }
    test("a failed hint is not retried until the next commit signal") {
        runTest {
            val publication = PublicationFixture()
            HintConnection().use { connection ->
                val events = connection.editorUpdates(publication, backgroundScope)
                try {
                    connection.transport.failNextPublish(TransportError.Unavailable())
                    events.configure(connection.address, connection.communicator)
                    connection.transport.awaitCount(1)
                    advanceUntilIdle()
                    connection.transport.hints().size shouldBe 1
                    events.committed(commit("one", "quest"))
                    connection.transport.awaitCount(2)
                } finally {
                    events.close()
                    publication.close()
                }
            }
        }
    }
    test("connection replacement cancels a blocked send and sends a fresh hint") {
        runTest {
            val publication = PublicationFixture()
            val blocked = BlockingPublishTransport()
            val telemetry = TelemetryTestHarness.create()
            HintConnection().use { replacement ->
                val events = replacement.editorUpdates(publication, backgroundScope)
                try {
                    events.configure(
                        replacement.address,
                        Communicator(blocked, telemetry.telemetry, ContextPropagators.noop()),
                    )
                    withTimeout(2.seconds) { blocked.started.await() }
                    events.configure(replacement.address, replacement.communicator)
                    withTimeout(2.seconds) { blocked.cancelled.await() }
                    replacement.transport.awaitCount(1)
                } finally {
                    events.close()
                    publication.close()
                    blocked.close()
                    telemetry.close()
                }
            }
        }
    }
}

/** Each commit a hint names with the resources it names for it. */
private fun AuthoringChanged.told(): List<Pair<String, List<String>>> =
    commits.map { told -> told.commit.value to told.resources.map { it.value } }
