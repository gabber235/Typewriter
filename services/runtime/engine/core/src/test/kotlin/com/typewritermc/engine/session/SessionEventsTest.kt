package com.typewritermc.engine.session

import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.events.ProtagonistJoined
import com.typewritermc.events.ProtagonistLeft
import com.typewritermc.events.SessionArrived
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.toJavaDuration

/**
 * The core session events of engines of one Realm on virtual time, over the memory sessions bucket the bucket contract
 * keeps honest. A session arrives where it is claimed; a protagonist joins when its first session begins and leaves
 * once its last one ended, on the engine that held it last.
 */
val SessionEventsTest by testSuite {
    test(
        "SESSIONEV-1 a session arrives at its claim while the bucket is unreachable, and its protagonist joins once the first write lands",
    ) {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val engine = sessions.engine("engine-a")
        val log = sessions.events(engine)
        val session = sessions.player()

        engine.buckets.unreachable = true
        engine.online.join(session)
        sessions.store.advance(sessions.timings.lease.refresh)
        val unreachable = log.all

        engine.buckets.unreachable = false
        sessions.store.advance(sessions.timings.lease.refresh * 2)

        unreachable shouldContainExactly listOf(SessionArrived(session))
        log.all shouldContainExactly listOf(SessionArrived(session), ProtagonistJoined(session.protagonist))
    }

    test("SESSIONEV-2 a rejoin within the vacancy and a server move arrive again without a second join or a leave") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val old = sessions.engine("engine-a")
        val new = sessions.engine("engine-b")
        val oldLog = sessions.events(old)
        val newLog = sessions.events(new)
        val session = sessions.player()
        sessions.joined(old, session)

        old.online.quit(session)
        sessions.store.advance(sessions.timings.lease.vacancy / 2)
        sessions.joined(old, session)
        sessions.joined(new, session)
        old.online.quit(session)
        sessions.store.advance(sessions.timings.lease.ttl * 3)

        oldLog.all shouldContainExactly
            listOf(SessionArrived(session), ProtagonistJoined(session.protagonist), SessionArrived(session))
        newLog.all shouldContainExactly listOf(SessionArrived(session))
    }

    test("SESSIONEV-3 a protagonist leaves once its last session's vacancy passed, on the engine that held it last") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val engine = sessions.engine("engine-a")
        val other = sessions.engine("engine-b")
        val log = sessions.events(engine)
        val otherLog = sessions.events(other, kinds = listOf(ProtagonistLeft::class))
        val session = sessions.player()
        sessions.joined(engine, session)

        engine.online.quit(session)
        sessions.store.advance(sessions.timings.lease.vacancy - 1.milliseconds)
        val withinVacancy = log.all
        sessions.store.advance(sessions.timings.lease.ttl)

        withinVacancy shouldContainExactly listOf(SessionArrived(session), ProtagonistJoined(session.protagonist))
        log.all shouldContainExactly
            listOf(SessionArrived(session), ProtagonistJoined(session.protagonist), ProtagonistLeft(session.protagonist))
        otherLog.all.shouldBeEmpty()
    }

    test("SESSIONEV-4 a protagonist with a panel tab still open does not leave when its game session ends; it leaves on the panel") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val game = sessions.engine("engine-a")
        val panel = sessions.engine("panel.realm")
        val gameLog = sessions.events(game, kinds = listOf(ProtagonistLeft::class))
        val panelLog = sessions.events(panel, kinds = listOf(ProtagonistLeft::class))
        val session = sessions.player()
        val tab = session.copy(id = sessions.player().id)
        sessions.joined(game, session)
        sessions.joined(panel, tab)

        game.online.quit(session)
        sessions.store.advance(sessions.timings.lease.ttl * 3)
        val tabOpen = gameLog.all + panelLog.all
        panel.online.quit(tab)
        sessions.store.advance(sessions.timings.lease.ttl)

        tabOpen.shouldBeEmpty()
        gameLog.all.shouldBeEmpty()
        panelLog.all shouldContainExactly listOf(ProtagonistLeft(session.protagonist))
    }

    test("SESSIONEV-5 a key that expired under a live claim is written back as a session arriving again, with no join or leave") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val engine = sessions.engine("engine-a")
        val log = sessions.events(engine)
        val session = sessions.player()
        sessions.joined(engine, session)

        engine.buckets.unreachable = true
        sessions.store.advance(sessions.timings.lease.ttl * 2)
        engine.buckets.unreachable = false
        sessions.store.advance(sessions.timings.lease.ttl * 3)

        log.all shouldContainExactly listOf(SessionArrived(session), ProtagonistJoined(session.protagonist), SessionArrived(session))
    }

    test("SESSIONEV-6 a reloaded engine takes its sessions over: they arrive again, and their protagonists neither join nor leave") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val before = sessions.engine("engine-a")
        val beforeLog = sessions.events(before)
        val session = sessions.player()
        sessions.joined(before, session)

        sessions.stop(before, beforeLog)
        val after = sessions.engine("engine-a", online = mapOf(session to KeyValueStore.Memory.START))
        val afterLog = sessions.events(after)
        sessions.store.advance(sessions.timings.lease.ttl * 3)

        beforeLog.all shouldContainExactly listOf(SessionArrived(session), ProtagonistJoined(session.protagonist))
        afterLog.all shouldContainExactly listOf(SessionArrived(session))
    }

    test("SESSIONEV-7 of two first sessions that begin at once on two engines, only the one that began earlier joins") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val game = sessions.engine("engine-a")
        val panel = sessions.engine("panel.realm")
        val gameLog = sessions.events(game, kinds = listOf(ProtagonistJoined::class))
        val panelLog = sessions.events(panel, kinds = listOf(ProtagonistJoined::class))
        val session = sessions.player()
        val tab = session.copy(id = sessions.player().id)

        panel.online.join(tab, KeyValueStore.Memory.START + 1.milliseconds.toJavaDuration())
        game.online.join(session, KeyValueStore.Memory.START)
        sessions.store.advance(sessions.timings.lease.ttl)

        gameLog.all shouldContainExactly listOf(ProtagonistJoined(session.protagonist))
        panelLog.all.shouldBeEmpty()
    }

    test("SESSIONEV-8 an engine follows the sessions bucket only for protagonists a session handler waits on, and stops after the grace") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val arrivals = sessions.engine("engine-a")
        val leaves = sessions.engine("engine-b")
        sessions.events(arrivals, kinds = listOf(SessionArrived::class))
        val log = sessions.events(leaves, kinds = listOf(ProtagonistLeft::class))
        val (first, second) = List(2) { sessions.player() }
        sessions.joined(arrivals, first)
        sessions.joined(leaves, second)
        val whileHeld = arrivals.buckets.watching to leaves.buckets.watching

        leaves.online.quit(second)
        sessions.store.advance(sessions.timings.lease.ttl)
        val left = log.all
        sessions.store.advance(SessionHarness.DEMAND_GRACE)

        whileHeld.first.shouldBeEmpty()
        whileHeld.second.size shouldBe 1
        left shouldContainExactly listOf(ProtagonistLeft(second.protagonist))
        leaves.buckets.watching.shouldBeEmpty()
    }
}
