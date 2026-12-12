package com.typewritermc.realm.checking

import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.HookGate
import com.typewritermc.realm.testing.commit
import com.typewritermc.realm.testing.cover
import com.typewritermc.realm.testing.createEntry
import com.typewritermc.realm.testing.entryRef
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.hookCatalog
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.publicationBlockers
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.rerunSince
import com.typewritermc.realm.testing.resources
import com.typewritermc.realm.testing.setFormula
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.settledRuns
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.statusesOf
import com.typewritermc.realm.testing.warningsOn
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureStaticEntryDefinition
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.withContext
import skirout.editor.v1.checking.FindingStatus

val EngineCoverageTest by testSuite {
    val page =
        setup("engine-coverage") {
            formulaPage {
                smith()
                formula("broken", entryRef, "missing_name")
            }
        }
    val entry = FixtureStaticEntryDefinition.id
    val noVault = listOf("needs the Vault plugin")

    test("an entry no engine runs carries a warning naming everything it needs") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            cover(entry to listOf("needs the Vault plugin", "needs the Economy plugin"))

            warningsOn(demo.smith) shouldBe
                listOf("No engine runs Fixture static entry: it needs the Vault plugin; needs the Economy plugin.")
        }
    }

    test("an entry no engine runs does not block publication") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            cover(entry to noVault)
            warningsOn(demo.smith).shouldNotBeEmpty()

            publicationBlockers().filter { it.primary?.resource == demo.smith }.shouldBeEmpty()
        }
    }

    test("the warning disappears once an engine runs the entry") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            cover(entry to noVault)
            warningsOn(demo.smith).shouldNotBeEmpty()

            cover()

            warningsOn(demo.smith).shouldBeEmpty()
        }
    }

    test("a coverage change reruns only the checks of entries of the type it is about") {
        val withFormula =
            setup("engine-coverage-reruns") {
                formulaPage {
                    smith()
                    formula("total", intUse, "1 + 1")
                }
            }
        withSetup(withFormula, catalog = routeFixtureCatalog, countsRuns = true) { demo ->
            val before = settledRuns()

            cover(entry to noVault)
            settle()

            rerunSince(before).resources() shouldBe setOf(demo.smith)
        }
    }

    test("a commit reply holds a finding current only while its revision has the coverage the finding was judged on") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            cover(entry to noVault)
            settle()
            val judged = checks.findings()
            findings = { judged }

            commit(rename(demo.named("broken"), "kept")).shouldBeCommitted().statusesOf("no_engine_runs") shouldBe
                listOf(FindingStatus.CURRENT)

            cover()

            commit(rename(demo.named("broken"), "after")).shouldBeCommitted().statusesOf("no_engine_runs") shouldBe
                listOf(FindingStatus.OUTDATED)
        }
    }

    test("a coverage change waits for the save admission holds, and that save's reply carries the coverage before it") {
        withSetup(page, catalog = hookCatalog()) { demo ->
            cover(entry to noVault)
            settle()
            val judged = checks.findings()
            findings = { judged }
            val gated = createEntry("gated")
            val edit = prepare(gated.edit.intents + setFormula(demo.named("broken"), "gated"))
            val gate = HookGate.arm()
            withContext(Dispatchers.Default) {
                val saving = async { commit(edit) }
                gate.awaitHeld()
                // Runs until it waits for admission, so it is waiting while the save is held.
                val covering = async(start = CoroutineStart.UNDISPATCHED) { cover() }

                gate.release()

                saving.await().shouldBeCommitted().statusesOf("no_engine_runs") shouldBe listOf(FindingStatus.CURRENT)
                covering.await()
            }
            warningsOn(demo.smith).shouldBeEmpty()
        }
    }
}
