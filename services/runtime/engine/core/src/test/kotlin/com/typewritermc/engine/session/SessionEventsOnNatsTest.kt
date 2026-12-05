package com.typewritermc.engine.session

import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.events.ProtagonistJoined
import com.typewritermc.events.ProtagonistLeft
import com.typewritermc.events.SessionArrived
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.delay
import kotlin.time.Duration.Companion.seconds

/**
 * The session events two engines of one Realm run on a real nats-server, end to end: the broker alone decides which
 * claim wins and when a key expires. Keys live minutes and a vacancy lasts 1 s, so what must end is waited for with a
 * bound far above the vacancy; every ordering and timing rule is proven on virtual time in SessionEventsTest.
 */
val SessionEventsOnNatsTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    val harness = testFixture { SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER) }
    val ends = SessionHarness.BROKER.lease.vacancy + 30.seconds

    test("SESSION-E1 a session arrives on the engine that takes it, on a join and again on a server move") {
        harness().createBucket()
        val old = harness().engine("engine-a")
        val new = harness().engine("engine-b")
        val oldEvents = harness().events(old)
        val newEvents = harness().events(new)
        val session = harness().player()

        harness().joined(old, session)
        harness().store.eventually { SessionArrived(session) in oldEvents.all }

        harness().joined(new, session)
        harness().store.eventually { SessionArrived(session) in newEvents.all }
    }

    test("SESSION-E2 a protagonist joins only when it had no session key anywhere, not on a rejoin or a server move") {
        harness().createBucket()
        val old = harness().engine("engine-a")
        val new = harness().engine("engine-b")
        val oldEvents = harness().events(old)
        val newEvents = harness().events(new)
        val session = harness().player()
        harness().joined(old, session)
        harness().store.eventually { ProtagonistJoined(session.protagonist) in oldEvents.all }

        old.online.quit(session)
        old.online.join(session)
        harness().store.eventually { oldEvents.all.count { it == SessionArrived(session) } == 2 }
        harness().joined(new, session)
        harness().store.eventually { SessionArrived(session) in newEvents.all }

        oldEvents.all.count { it == ProtagonistJoined(session.protagonist) } shouldBe 1
        newEvents.all shouldNotContain ProtagonistJoined(session.protagonist)
    }

    test("SESSION-E3 a protagonist leaves once its last session expired, run by the engine that held it last") {
        harness().createBucket()
        val old = harness().engine("engine-a")
        val new = harness().engine("engine-b")
        val oldEvents = harness().events(old)
        val newEvents = harness().events(new)
        val session = harness().player()
        harness().joined(old, session)
        harness().joined(new, session)

        new.online.quit(session)

        harness().store.eventually(within = ends) { ProtagonistLeft(session.protagonist) in newEvents.all }
        delay(SessionHarness.BROKER.lease.refresh * 2)
        oldEvents.all shouldNotContain ProtagonistLeft(session.protagonist)
    }

    test("SESSION-E4 a protagonist does not leave while another of its sessions remains") {
        harness().createBucket()
        val minecraft = harness().engine("engine-a")
        val panel = harness().engine("panel.realm")
        val minecraftEvents = harness().events(minecraft)
        val panelEvents = harness().events(panel)
        val session = harness().player()
        val tab = Session(session.protagonist, SessionId("tab"))
        harness().joined(minecraft, session)
        harness().joined(panel, tab)

        minecraft.online.quit(session)
        harness().store.eventually(within = ends) { harness().entry(session.protagonist, session.id) == null }
        delay(SessionHarness.BROKER.lease.refresh * 2)
        minecraftEvents.all shouldNotContain ProtagonistLeft(session.protagonist)
        panelEvents.all shouldNotContain ProtagonistLeft(session.protagonist)

        panel.online.quit(tab)
        harness().store.eventually(within = ends) { ProtagonistLeft(session.protagonist) in panelEvents.all }
    }

    test("SESSION-E5 a value under the protagonist's keys that no engine can read does not stop a later leave") {
        harness().createBucket()
        val engine = harness().engine("engine-a")
        val events = harness().events(engine)
        val session = harness().player()
        harness().joined(engine, session)

        harness().unreadable(session.protagonist, SessionId("damaged"))
        engine.online.quit(session)

        harness().store.eventually(within = ends) { ProtagonistLeft(session.protagonist) in events.all }
    }

    test("SESSION-E6 a damaged value under any session key of a joining player does not stop its session from starting") {
        harness().createBucket()
        val engine = harness().engine("engine-a")
        val events = harness().events(engine)
        val session = harness().player()
        harness().truncated(session.protagonist, session.id)
        harness().unreadable(session.protagonist, SessionId("other-tab"))

        engine.online.join(session)

        harness().store.eventually { SessionArrived(session) in events.all }
        harness().store.eventually { harness().entry(session.protagonist, session.id)?.holder == engine.id }
    }
}
