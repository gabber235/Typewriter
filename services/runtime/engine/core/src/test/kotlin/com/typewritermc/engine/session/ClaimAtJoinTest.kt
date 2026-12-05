package com.typewritermc.engine.session

import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.book
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.sequencePage
import com.typewritermc.events.Event
import com.typewritermc.events.EventContext
import com.typewritermc.events.EventKey
import com.typewritermc.events.SessionArrived
import com.typewritermc.formula.Var
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.nulls.shouldNotBeNull
import java.util.concurrent.CopyOnWriteArrayList

/**
 * An engine claims a session at once when it joins, on the thread that changes the online set, so a source event of the
 * same platform event decides for a held player and the session's arrival queues first.
 */
val ClaimAtJoinTest by testSuite {
    test("CLAIM-1 a session that joins is claimed on the joining thread before the join returns") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val engine = sessions.engine("engine-a")
        val session = sessions.player()

        engine.online.join(session)

        engine.keeper.claims.keys shouldContain session
    }

    test("CLAIM-2 a source event in the same tick as the join is decided, and its chain queues after the session arrived") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val engine = sessions.engine("engine-a")
        val session = sessions.player()
        val poke = plainSource(Poke::class)
        val ran = CopyOnWriteArrayList<Event>()
        val events =
            sessions.ticked(
                engine,
                poke,
                after(Poke::class) { event, _ -> ran += event },
                after(SessionArrived::class) { event, _ -> ran += event },
            )

        engine.online.join(session)
        poke.keys shouldContain EventKey(session.protagonist, Unit)
        poke.fire(Poke(session.protagonist)).shouldNotBeNull()

        events.parked shouldContainExactly listOf("SessionArrived", "Poke")
        events.ticks.end()
        sessions.store.settle()
        ran shouldContainExactly listOf(SessionArrived(session), Poke(session.protagonist))
    }

    test("CLAIM-3 an event entry in a conditional book starts its chain for a player whose join came in the same tick") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val engine = sessions.engine("engine-a")
        val session = sessions.player()
        val said = plainSource(Said::class)
        val reached = StepsReached()
        val events = sessions.ticked(engine, said, Event_startHandler(), reached.handler)
        events.publish(
            FormulaPublication(
                book("members", Var.Computed(formula("protagonist.principal.id == \"${session.protagonist.principal.id}\""))),
                sequencePage("sequence", book = "members"),
                saidEntry("greet", next = listOf("welcome")),
                saidEntry("welcome", Var.Value<Boolean, EventContext<Said>>(false)),
            ).content(),
        )

        engine.online.join(session)
        said.fire(Said(session.protagonist, "hello")).shouldNotBeNull()
        events.ticks.end()
        sessions.store.settle()
        events.ticks.end()
        sessions.store.settle()

        reached.names shouldContainExactly listOf("welcome")
    }
}
