package com.typewritermc.loader.rollout

import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.api.work.testing.RecordedWork
import com.typewritermc.loader.artifact.ReconnectingSharedArtifactAccess
import com.typewritermc.loader.artifact.testing.BLOB
import com.typewritermc.loader.artifact.testing.REALM
import com.typewritermc.loader.artifact.testing.answerMetadata
import com.typewritermc.loader.rollout.testing.gameRuntimeHosts
import com.typewritermc.loader.rollout.testing.realmRuntimeHosts
import com.typewritermc.loader.testing.hostedConnection
import com.typewritermc.loader.testing.sharedPublication
import com.typewritermc.loader.work.counted
import com.typewritermc.services.libs.communicator.testing.FakeMessageTransport
import com.typewritermc.services.libs.filetransfer.blob.BlobResult
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe

/** Each runtime a host stages sees the host through its own view, so the work it causes names it. */
val SessionRuntimeHostsTest by testSuite {
    test("a runtime's messaging counts as its own work in the host's total") {
        val recorded = RecordedWork()
        val transport = FakeMessageTransport()
        transport.answerMetadata()
        val hosts = gameRuntimeHosts(recorded.work).also { it.follow(hostedConnection(transport)) }
        val engine = WorkRuntime("primary engine")

        ReconnectingSharedArtifactAccess(REALM, hosts.open(engine).messaging).metadata(BLOB.digest) shouldBe BlobResult.Success(BLOB)

        recorded.runtimes shouldContainExactly listOf(engine)
        recorded.work.count shouldBe 0
    }

    test("on a Realm host, a runtime's read of its Realm's shared artifacts counts as its own work in the host's total") {
        val recorded = RecordedWork()
        val stored = sharedPublication()
        val hosts = realmRuntimeHosts(recorded.work) { work -> stored.service.counted(work) }
        val engine = WorkRuntime("primary engine")

        hosts.open(engine).sharedArtifacts.metadata(stored.command.blob.digest) shouldBe BlobResult.Success(stored.command.blob)

        recorded.runtimes shouldContainExactly listOf(engine)
        recorded.work.count shouldBe 0
    }

    test("on any other host, a runtime reads its Realm's shared artifacts over its own session, counted as its own work") {
        val recorded = RecordedWork()
        val transport = FakeMessageTransport()
        transport.answerMetadata()
        val hosts = gameRuntimeHosts(recorded.work).also { it.follow(hostedConnection(transport)) }
        val engine = WorkRuntime("primary engine")

        hosts.open(engine).sharedArtifacts.metadata(BLOB.digest) shouldBe BlobResult.Success(BLOB)

        recorded.runtimes shouldContainExactly listOf(engine)
        recorded.work.count shouldBe 0
    }

    test("a runtime's view follows every session the host replaces until the view closes") {
        val hosts = gameRuntimeHosts()
        val view = hosts.open(WorkRuntime("realm"))

        view.messaging.value shouldBe null
        hosts.follow(hostedConnection(FakeMessageTransport(), id = 1))
        view.messaging.value?.id shouldBe 1L
        view.close()
        hosts.follow(hostedConnection(FakeMessageTransport(), id = 2))

        view.messaging.value?.id shouldBe 1L
    }
}
