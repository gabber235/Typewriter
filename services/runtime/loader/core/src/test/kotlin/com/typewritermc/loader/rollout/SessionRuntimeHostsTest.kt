package com.typewritermc.loader.rollout

import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ArtifactRequirement
import com.typewritermc.imprint.VersionConstraint
import com.typewritermc.loader.api.GameServer
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.artifact.ReconnectingSharedArtifactAccess
import com.typewritermc.loader.artifact.testing.BLOB
import com.typewritermc.loader.artifact.testing.REALM
import com.typewritermc.loader.artifact.testing.answerMetadata
import com.typewritermc.loader.deployment.PrimaryEngineTarget
import com.typewritermc.loader.deployment.RealmLoaderIntent
import com.typewritermc.loader.rollout.testing.gameRuntimeHosts
import com.typewritermc.loader.rollout.testing.realmRuntimeHosts
import com.typewritermc.loader.testing.hostedConnection
import com.typewritermc.loader.testing.sharedPublication
import com.typewritermc.loader.work.counted
import com.typewritermc.services.libs.communicator.testing.FakeMessageTransport
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.BlobResult
import com.typewritermc.services.libs.registrar.ServiceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe

/** Each runtime a host stages sees the host through its own view, so the work it causes names it. */
val SessionRuntimeHostsTest by testSuite {
    test("a runtime's messaging counts as its own work in the host's total") {
        val work = InFlightWork()
        val transport = FakeMessageTransport()
        var whileAsked = listOf<WorkRuntime?>()
        transport.answerMetadata { whileAsked = work.items.map { it.runtime } }
        val hosts = gameRuntimeHosts(work).also { it.follow(hostedConnection(transport)) }
        val engine = WorkRuntime("primary engine")

        ReconnectingSharedArtifactAccess(REALM, hosts.open(engine).messaging).metadata(BLOB.digest) shouldBe BlobResult.Success(BLOB)

        whileAsked shouldContainExactly listOf(engine)
        work.count shouldBe 0
    }

    test("on a Realm host, a runtime's read of its Realm's shared artifacts counts as its own work in the host's total") {
        val work = InFlightWork()
        val stored = sharedPublication()
        var whileRead = listOf<WorkRuntime?>()
        val read =
            object : SharedArtifactAccess by stored.service {
                override suspend fun metadata(digest: ArtifactDigest) =
                    stored.service.metadata(digest).also { whileRead = work.items.map { it.runtime } }
            }
        val hosts = realmRuntimeHosts(work) { counting -> read.counted(counting) }
        val engine = WorkRuntime("primary engine")

        hosts.open(engine).sharedArtifacts.metadata(stored.command.blob.digest) shouldBe BlobResult.Success(stored.command.blob)

        whileRead shouldContainExactly listOf(engine)
        work.count shouldBe 0
    }

    test("on any other host, a runtime reads its Realm's shared artifacts over its own session, counted as its own work") {
        val work = InFlightWork()
        val transport = FakeMessageTransport()
        var whileAsked = listOf<WorkRuntime?>()
        transport.answerMetadata { whileAsked = work.items.map { it.runtime } }
        val hosts = gameRuntimeHosts(work).also { it.follow(hostedConnection(transport)) }
        val engine = WorkRuntime("primary engine")

        hosts.open(engine).sharedArtifacts.metadata(BLOB.digest) shouldBe BlobResult.Success(BLOB)

        whileAsked shouldContainExactly listOf(engine)
        work.count shouldBe 0
    }

    val realmHost =
        ArtifactHostAssignment(
            realmId = RealmId("quests"),
            roles = RuntimePlacement.entries.toSet(),
            primaryEngine = PrimaryEngineTarget(ArtifactId("typewritermc:paper"), VersionConstraint("^1")),
            intent = RealmLoaderIntent(ArtifactRequirement(ArtifactId("typewritermc:panel"), VersionConstraint("^1"))),
            engineInstance = "server",
        )
    val gameHost = ArtifactHostAssignment(RealmId("quests"), setOf(RuntimePlacement.PRIMARY_ENGINE), engineInstance = "server")
    val listed =
        RealmEngines(
            RealmId("quests"),
            revision = 1,
            engines = mapOf("server" to ListedEngine("host", "Lobby"), "survival" to ListedEngine("other", "Survival")),
        )

    test("a Realm host knows every engine of its Realm with the service that runs it, and any other host knows none") {
        realmHost.attachedEngines(ServiceId("host"), listed) shouldBe
            mapOf("panel.quests" to "host", "server" to "host", "survival" to "other")
        realmHost.attachedEngines(ServiceId("host"), null) shouldBe null
        realmHost.attachedEngines(ServiceId("host"), listed.copy(realmId = RealmId("arena"))) shouldBe null
        gameHost.attachedEngines(ServiceId("host"), listed) shouldBe null
    }

    test("a Realm host knows its game servers by name and which of them are gone, never its panel engine") {
        realmHost.gameServers(listed, present = setOf(ServiceId("host"))) shouldBe
            mapOf("server" to GameServer("Lobby", connected = true), "survival" to GameServer("Survival", connected = false))
        realmHost.gameServers(listed, present = null)?.values?.all { it.connected } shouldBe true
        realmHost.gameServers(null, present = emptySet()) shouldBe null
        gameHost.gameServers(listed, present = null) shouldBe null
    }

    test("a host without a topology is a game server of its own") {
        realmHost.gameServers(listed.copy(engines = emptyMap()), present = null) shouldBe
            mapOf("server" to GameServer("this server", connected = true))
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
