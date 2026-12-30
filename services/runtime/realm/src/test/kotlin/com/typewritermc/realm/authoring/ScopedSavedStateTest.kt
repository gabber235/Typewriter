package com.typewritermc.realm.authoring

import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.demoOneDefinitions
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.graphWorkOf
import com.typewritermc.realm.testing.hookCatalog
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.submissionOf
import com.typewritermc.realm.testing.unobserved
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.cases
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.AuthoringState
import skirout.kernel.v1.resource_id.ResourceId

/** What a scoped saved state holds and costs: the links at its resources, whatever else the realm saved. */
val ScopedSavedStateTest by testSuite {
    fun page(elements: Int) =
        setup("scoped-state-$elements") {
            formulaPage {
                smith()
                demoOneDefinitions()
                repeat(elements) { definition("n$it", intUse, it) }
            }
        }

    fun RealmFixture.state(scope: AuthoringScope): AuthoringState =
        unobserved { work -> views.read { it.savedState({ emptyList() }, scope, owner.window, work) } }

    fun only(vararg resources: ResourceId) = AuthoringScope.ResourcesWrapper(resources.toList())

    test("a scope holds each link at either end of its resources once, in the order of the whole state") {
        withSetup(page(3), catalog = hookCatalog()) { page ->
            val all = state(AuthoringScope.WHOLE).links
            val scopes = resources.keys.map { arrayOf(it) } + listOf(arrayOf(page.total, page.baseReward), arrayOf(page.pageId, page.total))

            for (scope in scopes) {
                val links = state(only(*scope)).links
                links.shouldNotBeEmpty()
                links shouldBe all.filter { it.first in scope || it.second in scope }
            }
            state(only()).links shouldBe emptyList()
        }
    }

    test("a save, its resend and a read of a scope never collect the links of the whole realm") {
        withSetup(page(3), catalog = hookCatalog(), countsRuns = true) { page ->
            // The setup's own commits ask for the whole state.
            val before = graphRuns.runsOf(JudgedLinks)
            for ((name, scope) in listOf("none" to only(), "one" to only(page.total))) {
                val edit = prepare(listOf(rename(page.total, name)))
                val submission = submissionOf(SubmissionKey(name), owner.window, scope)

                commit(edit, submission).shouldBeCommitted()
                commit(edit, submission).shouldBeCommitted()
            }

            graphRuns.runsOf(JudgedLinks) shouldBe before
        }
    }

    test("the reply of a save costs nothing for an empty scope, and the same for one resource however much else is saved") {
        suspend fun replies(elements: Int): List<Long> {
            lateinit var costs: List<Long>
            withSetup(page(elements), catalog = hookCatalog()) { page ->
                // The first reply that looks up who links to a resource files every link once.
                commit(prepare(listOf(rename(page.total, "warm"))), submissionOf(SubmissionKey("warm"), owner.window, only(page.total)))
                    .shouldBeCommitted()
                costs =
                    listOf(only(), only(page.total)).mapIndexed { index, scope ->
                        val edit = prepare(listOf(rename(page.total, "total_$index")))
                        val submission = submissionOf(SubmissionKey("save-$index"), owner.window, scope)
                        graphWorkOf(GraphOperation.COMMIT_REPLY) {
                            commit(edit, submission).shouldBeCommitted()
                            commit(edit, submission).shouldBeCommitted()
                        }
                    }
            }
            return costs
        }

        val small = replies(elements = 5)

        small.first() shouldBe 0
        replies(elements = cases(40, 200)) shouldBe small
    }
}
