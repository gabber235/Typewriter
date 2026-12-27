package com.typewritermc.realm.storage

import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.Refused
import com.typewritermc.stored.SUPERSEDED_RUN
import com.typewritermc.testing.routes.FixtureSkills
import com.typewritermc.testing.routes.ReportFixtureSkills
import com.typewritermc.testing.routes.fixtureSkills
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe

private const val SERVER = "server"
private const val PANEL = "panel.realm"
private val FIRST = mapOf("mining" to 50, "fishing" to 20)
private val SECOND = mapOf("mining" to 60)

private suspend fun QuietRealm.begin(
    run: String,
    after: String? = null,
): Decision = beginAs(SERVER, run, after)

private suspend fun QuietRealm.report(
    run: String,
    skills: Map<String, Int>,
    sender: String? = SERVER,
): Decision = submit(run, ReportFixtureSkills(FixtureSkills(engine(SERVER), skills), run), sender)

private fun QuietRealm.reported(): Map<String, Int>? = (stored(codec.wire(fixtureSkills(engine(SERVER)).place)) as FixtureSkills?)?.skills

val ServerReportsTest by testSuite {
    test("a server nobody joined reports before anything is published") {
        quietRealm(publication = null) {
            start(SERVER, PANEL)

            begin("run") shouldBe Committed
            report("run", FIRST) shouldBe Committed

            reported() shouldBe FIRST
        }
    }

    test("a report replaces the whole one before it, so what the server lost is gone") {
        quietRealm {
            start(SERVER, PANEL)
            begin("run")
            report("run", FIRST)

            report("run", SECOND) shouldBe Committed

            reported() shouldBe SECOND
        }
    }

    test("a run that another one replaced is refused and leaves the report of the new run") {
        quietRealm {
            start(SERVER, PANEL)
            begin("old")
            report("old", FIRST)
            begin("new", after = "old")
            report("new", SECOND)

            report("old", FIRST) shouldBe Refused(SUPERSEDED_RUN)

            reported() shouldBe SECOND
        }
    }

    test("a begin that arrives late does not take over from the run that began since") {
        quietRealm {
            start(SERVER, PANEL)
            begin("new")
            report("new", SECOND)

            begin("late") shouldBe Refused(SUPERSEDED_RUN)
            report("late", FIRST) shouldBe Refused(SUPERSEDED_RUN)

            report("new", FIRST) shouldBe Committed
            reported() shouldBe FIRST
        }
    }

    test("only one run takes over from the same predecessor, and the replaced ones cannot begin again") {
        quietRealm {
            start(SERVER, PANEL)
            begin("old")
            begin("new", after = "old") shouldBe Committed
            report("new", SECOND)

            begin("late", after = "old") shouldBe Refused(SUPERSEDED_RUN)
            begin("old") shouldBe Refused(SUPERSEDED_RUN)

            report("new", FIRST) shouldBe Committed
            reported() shouldBe FIRST
        }
    }

    test("a run that begins again with the predecessor it named before keeps its report") {
        quietRealm {
            start(SERVER, PANEL)
            begin("old")
            begin("new", after = "old")
            report("new", SECOND)

            begin("new", after = "old") shouldBe Committed

            reported() shouldBe SECOND
            report("new", FIRST) shouldBe Committed
        }
    }

    test("nobody but the server itself changes its report, also with the run that counts") {
        quietRealm {
            start(SERVER, PANEL)
            begin("run")
            report("run", FIRST)

            report("run", SECOND, sender = PANEL) shouldBe Refused(FOREIGN_REPORT)
            report("run", SECOND, sender = null) shouldBe Refused(FOREIGN_REPORT)

            reported() shouldBe FIRST
        }
    }

    test("a run that never began is refused") {
        quietRealm {
            start(SERVER, PANEL)

            report("run", FIRST) shouldBe Refused(SUPERSEDED_RUN)

            reported() shouldBe null
        }
    }

    test("a report stays while its server is offline, also when the realm restarts and does not know its topology yet") {
        quietRealm {
            start(SERVER, PANEL)
            begin("run")
            report("run", FIRST)

            start()
            reported() shouldBe FIRST
            start(SERVER, PANEL)

            reported() shouldBe FIRST
        }
    }

    test("an engine the topology dropped while the realm was down ends with its report, and the others stay") {
        quietRealm {
            start(SERVER, PANEL)
            val server = lifetime(SERVER)
            val panel = lifetime(PANEL)
            begin("run")
            report("run", FIRST)

            start(PANEL)

            lifetime(SERVER) shouldBe null
            reported() shouldBe null
            lifetime(PANEL) shouldBe panel

            start(SERVER, PANEL)
            lifetime(SERVER).shouldNotBeNull() shouldNotBe server
            reported() shouldBe null
        }
    }
}
