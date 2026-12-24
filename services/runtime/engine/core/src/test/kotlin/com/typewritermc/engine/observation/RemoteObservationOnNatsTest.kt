package com.typewritermc.engine.observation

import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.testing.shared
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.live.Beats
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.live.Vigor
import com.typewritermc.engine.live.VigorShape
import com.typewritermc.engine.live.VigorWriter
import com.typewritermc.engine.live.vigorCodec
import com.typewritermc.engine.live.vigorKey
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.live.LiveAnswer
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

/** Live values and events of one engine observed by others, through a real nats-server. */
val RemoteObservationOnNatsTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("WATCH-1 two engines read one value of a player elsewhere, across a move, and its source closes with the last reader") {
        SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER).use { sessions ->
            sessions.createBucket()
            val session = sessions.player()
            val player = session.protagonist
            val old = Producing.start(sessions, "engine-a", player to 1.0)
            val new = Producing.start(sessions, "engine-b", player to 2.0)
            val first = Reading.start(sessions, "engine-c", player)
            val second = Reading.start(sessions, "engine-d", player)
            sessions.joined(old.engine.engine, session)

            sessions.store.eventually { old.beats.beat().let { first.vigor == 1.0 && second.vigor == 1.0 } }
            first.stopReading()
            sessions.joined(new.engine.engine, session)
            old.engine.engine.online
                .quit(session)
            sessions.store.eventually { new.beats.beat().let { second.vigor == 2.0 } }
            sessions.store.eventually { !old.beats.open }
            new.beats.open shouldBe true
            second.stopReading()

            sessions.store.eventually { !new.beats.open }
            listOf(old.engine, new.engine, first.engine, second.engine).forEach { it.close() }
        }
    }

    test("WATCH-2 a rule on one engine hears an event only another engine has a source of, which has no reader of its own") {
        SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER).use { sessions ->
            sessions.createBucket()
            val game = sessions.player()
            val panel = Session(game.protagonist, SessionId("panel"))
            val chat = plainSource(Said::class)
            val source = DeliveryEngine.start(sessions, "engine-a", parts = listOf(chat, shared(Said::class)), hears = emptySet())
            val reader = DeliveryEngine.start(sessions, "engine-b", parts = listOf(shared(Said::class)), hears = setOf(Said::class))
            sessions.joined(source.engine, game)
            sessions.joined(reader.engine, panel)

            sessions.store.eventually { chat.open }
            chat.fire(Said(game.protagonist, "hello"))
            chat.fire(Said(game.protagonist, "hello"))

            sessions.store.eventually { reader.heard.size == 2 }
            reader.heard shouldBe listOf("hello", "hello")
            source.heard shouldBe emptyList()
            sessions.joined(source.engine, panel)
            reader.engine.online.quit(panel)
            sessions.store.eventually { !chat.open }
            listOf(source, reader).forEach { it.close() }
        }
    }
}

/** An engine that can write a vigor and that nobody on it reads. */
private class Producing(
    val engine: DeliveryEngine,
    val beats: Beats,
) {
    companion object {
        suspend fun start(
            sessions: SessionHarness,
            id: String,
            vararg levels: Pair<Protagonist, Double>,
        ): Producing {
            val beats = Beats()
            val parts = listOf(beats, VigorWriter(*levels), VigorShape())
            return Producing(DeliveryEngine.start(sessions, id, parts = parts, hears = emptySet(), codec = vigorCodec), beats)
        }
    }
}

/** An engine without the player that reads their vigor until it stops. */
private class Reading(
    val engine: DeliveryEngine,
    private val key: LiveValue<Vigor>,
) {
    private val demand = engine.runtime.graph.observe(key)

    /** The vigor it reads now, or null while it reads none. */
    val vigor: Double?
        get() = (runCatching { engine.runtime.graph.read(key) }.getOrNull() as? LiveAnswer.Present)?.value?.value

    fun stopReading() = demand.close()

    companion object {
        suspend fun start(
            sessions: SessionHarness,
            id: String,
            player: Protagonist,
        ) = Reading(
            DeliveryEngine.start(sessions, id, parts = listOf(VigorShape()), hears = emptySet(), codec = vigorCodec),
            LiveValue(vigorKey(player)),
        )
    }
}
