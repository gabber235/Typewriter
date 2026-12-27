package com.typewritermc.realm.edit

import com.typewritermc.loader.api.GameServer
import com.typewritermc.realm.authoring.ServerKnowledge
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.storage.QuietRealm
import com.typewritermc.realm.storage.quietRealm
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.oreReport
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.stored.Committed
import com.typewritermc.testing.routes.FixtureOresDefinition
import com.typewritermc.testing.routes.ReportFixtureOres
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.nondeterministic.eventually
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import skirout.editor.v1.type_catalog.DataValue
import kotlin.time.Duration.Companion.seconds

private const val DUNGEONS = "dungeons"
private const val LOBBY = "lobby"
private val DUNGEONS_ONLINE = GameServer("Dungeons", connected = true)

/** A realm whose authoring view follows [servers] and what they store in [stored]. */
private class FollowedServers(
    private val realm: RealmFixture,
    private val stored: QuietRealm,
    val servers: MutableStateFlow<Map<String, GameServer>?>,
) {
    /** The topology attaches exactly [listed]. */
    suspend fun attach(vararg listed: Pair<String, GameServer>) {
        stored.start(*listed.map { it.first }.toTypedArray())
        servers.value = listed.toMap()
    }

    suspend fun report(
        engine: String,
        ores: Map<String, Int>,
    ) = stored.submit("run of $engine", ReportFixtureOres(oreReport(engine, ores), "run of $engine"), engine) shouldBe Committed

    suspend fun begin(engine: String) = stored.beginAs(engine, "run of $engine") shouldBe Committed

    fun known(): ServerKnowledge = realm.views.read { it.servers }

    /** Waits until the view knows the servers now attached and exactly these [reports] of theirs. */
    suspend fun knows(vararg reports: Pair<String, Map<String, Int>>) {
        val expected =
            reports.associate { (engine, ores) -> engine to DataValue.serializer.toJson(stored.codec.encode(oreReport(engine, ores))) }
        eventually(5.seconds) {
            val known = known()
            known.servers shouldBe servers.value
            known.reports[FixtureOresDefinition.id] shouldBe expected
        }
    }
}

private suspend fun followedServers(test: suspend FollowedServers.() -> Unit) =
    withSetup(setup("followed-servers") { formulaPage { smith() } }, catalog = routeFixtureCatalog) {
        val realm = this
        quietRealm {
            val servers = MutableStateFlow<Map<String, GameServer>?>(null)
            val follower = ServerKnowledgeFollower(servers, store, realm.views, realm.owner, retries)
            coroutineScope {
                val following = launch(Dispatchers.IO) { follower.follow() }
                FollowedServers(realm, this@quietRealm, servers).test()
                following.cancelAndJoin()
            }
        }
    }

val ServerKnowledgeFollowerTest by testSuite {
    test("the view follows each report a server stores, also over the one before it") {
        followedServers {
            attach(DUNGEONS to DUNGEONS_ONLINE)
            knows()
            begin(DUNGEONS)
            report(DUNGEONS, mapOf("coal" to 50))
            knows(DUNGEONS to mapOf("coal" to 50))

            report(DUNGEONS, mapOf("gold" to 10))

            knows(DUNGEONS to mapOf("gold" to 10))
        }
    }

    test("a server that goes offline keeps its report, and one that leaves the topology takes it along") {
        followedServers {
            attach(DUNGEONS to DUNGEONS_ONLINE, LOBBY to GameServer("Lobby", connected = true))
            begin(DUNGEONS)
            begin(LOBBY)
            report(DUNGEONS, mapOf("coal" to 50))
            report(LOBBY, mapOf("gold" to 10))
            knows(DUNGEONS to mapOf("coal" to 50), LOBBY to mapOf("gold" to 10))

            servers.value = servers.value.orEmpty() + (DUNGEONS to DUNGEONS_ONLINE.copy(connected = false))
            knows(DUNGEONS to mapOf("coal" to 50), LOBBY to mapOf("gold" to 10))

            attach(DUNGEONS to DUNGEONS_ONLINE)
            knows(DUNGEONS to mapOf("coal" to 50))
        }
    }

    test("while the topology is unknown the view knows no servers") {
        followedServers {
            attach(DUNGEONS to DUNGEONS_ONLINE)
            begin(DUNGEONS)
            report(DUNGEONS, mapOf("coal" to 50))
            knows(DUNGEONS to mapOf("coal" to 50))

            servers.value = null

            eventually(5.seconds) { known() shouldBe ServerKnowledge.UNKNOWN }
        }
    }
}
