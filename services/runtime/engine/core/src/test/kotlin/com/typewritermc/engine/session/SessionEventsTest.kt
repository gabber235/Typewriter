package com.typewritermc.engine.session

import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.events.ProtagonistJoined
import com.typewritermc.events.ProtagonistLeft
import com.typewritermc.events.SessionArrived
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.milliseconds

/**
 * The core session events of engines of one Realm on virtual time, over a memory bucket the bucket contract keeps
 * honest: each engine runs an event runtime over its session keeper, and what an engine follows of the sessions bucket
 * is what its graph demands.
 */
val SessionEventsTest by testSuite {
    test("SESSION-E7 a held protagonist's sessions are followed while it is held, and no longer once the grace after it left passed") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val engine = sessions.engine("engine-a")
        val events = sessions.events(engine)
        val session = sessions.player()
        val prefix = protagonistKeys(session.protagonist)

        sessions.joined(engine, session)
        sessions.store.settle()
        engine.buckets.watching shouldContain prefix

        engine.online.quit(session)
        sessions.store.eventually { ProtagonistLeft(session.protagonist) in events.all }
        sessions.store.advance(SessionHarness.DEMAND_GRACE / 2)
        engine.buckets.watching shouldContain prefix

        sessions.store.advance(SessionHarness.DEMAND_GRACE * 2)
        engine.buckets.watching shouldNotContain prefix
    }

    test(
        "SESSION-E8 a session whose key expired while its protagonist stayed connected arrives again each time its key is written back",
    ) {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val engine = sessions.engine("engine-a")
        val events = sessions.events(engine)
        val session = sessions.player()
        sessions.joined(engine, session)
        sessions.store.eventually { ProtagonistJoined(session.protagonist) in events.all }

        (2..3).forEach { arrivals ->
            engine.buckets.unreachable = true
            sessions.store.advance(sessions.timings.lease.ttl + sessions.timings.lease.refresh)
            sessions.entry(session.protagonist, session.id).shouldBeNull()
            engine.buckets.unreachable = false

            sessions.store.eventually { events.all.count { it == SessionArrived(session) } == arrivals }
        }
        events.all.count { it == ProtagonistJoined(session.protagonist) } shouldBe 1
        events.all shouldNotContain ProtagonistLeft(session.protagonist)
    }

    test(
        "SESSION-E9 a takeover keeps the meanings: the session arrives on the new engine, nobody joins again, and only the last holder sees the leave",
    ) {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val old = sessions.engine("engine-a")
        val new = sessions.engine("engine-b")
        val oldEvents = sessions.events(old)
        val newEvents = sessions.events(new)
        val session = sessions.player()
        sessions.joined(old, session)
        sessions.store.eventually { ProtagonistJoined(session.protagonist) in oldEvents.all }

        sessions.store.advance(100.milliseconds)
        sessions.joined(new, session)
        old.online.quit(session)
        sessions.store.eventually { SessionArrived(session) in newEvents.all }

        new.online.quit(session)
        sessions.store.eventually { ProtagonistLeft(session.protagonist) in newEvents.all }
        sessions.store.advance(sessions.timings.lease.refresh * 2)
        newEvents.all shouldNotContain ProtagonistJoined(session.protagonist)
        oldEvents.all shouldNotContain ProtagonistLeft(session.protagonist)
        oldEvents.all.count { it == ProtagonistJoined(session.protagonist) } shouldBe 1
    }

    test("SESSION-E10 a reloaded engine takes its sessions over: they arrive again, nobody joins, and it still sees the leave") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val first = sessions.engine("engine-a")
        val firstEvents = sessions.events(first)
        val session = sessions.player()
        val connected = sessions.store.clock().instant()
        first.online.join(session, connected)
        sessions.store.eventually { ProtagonistJoined(session.protagonist) in firstEvents.all }

        sessions.stop(first, firstEvents)
        val reloaded = sessions.engine("engine-a", online = mapOf(session to connected))
        val reloadedEvents = sessions.events(reloaded)
        sessions.store.eventually { SessionArrived(session) in reloadedEvents.all }
        sessions.store.advance(sessions.timings.lease.refresh * 2)
        reloadedEvents.all shouldNotContain ProtagonistJoined(session.protagonist)

        reloaded.online.quit(session)
        sessions.store.eventually { ProtagonistLeft(session.protagonist) in reloadedEvents.all }
    }
}
