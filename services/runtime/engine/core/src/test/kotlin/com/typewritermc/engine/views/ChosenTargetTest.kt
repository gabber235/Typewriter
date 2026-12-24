package com.typewritermc.engine.views

import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.ActionRequest
import com.typewritermc.events.Origin
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.live.LiveAnswer
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Because
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Refused
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteEvaluation
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.withContext
import kotlin.time.Duration

/** Whom a panel user last chose is remembered for that user alone. */
val ChosenTargetTest by testSuite {
    val ada = user("ada")
    val grace = user("grace")
    val steve = Protagonist(PrincipalId("minecraft", "steve"))
    val alex = Protagonist(PrincipalId("minecraft", "alex"))

    test("a user reads who they chose, never the choice of another, and nothing while it is not loaded") {
        val content = FormulaPublication(saidEntry("start")).content()
        val codec = StoredCodec(content.values.catalog, content.values.bindings)
        val graph = EngineGraph(Engine(EngineId("panel")), emptyMap(), DemandGrace(Duration.ZERO))
        graph.publish(content)
        val places = listOf(ada, grace).map { codec.wire(chosenTarget(it).place) }

        fun chosen(user: Protagonist) = graph.read(RememberedTargets().query(RememberedTargetLiveShape().key(RememberedTarget(user, user))))

        fun follow(vararg rows: ChosenTarget) =
            graph.followStored(
                StoredView(rows.associate { codec.wire(chosenTarget(it.user).place) to codec.encode(it) }, emptyMap(), 0, true),
                places.toSet(),
            )

        shouldThrow<NotLoaded> { chosen(ada) }
        follow(ChosenTarget(ada, steve))
        chosen(ada) shouldBe LiveAnswer.Present(RememberedTarget(ada, steve))
        chosen(grace) shouldBe LiveAnswer.Absent(Because.Value)
        follow(ChosenTarget(ada, alex))
        chosen(ada) shouldBe LiveAnswer.Present(RememberedTarget(ada, alex))
        follow()
        chosen(ada) shouldBe LiveAnswer.Absent(Because.Value)
    }

    test("choosing replaces only the user's own choice, choosing nobody clears it, and a refused save fails") {
        val rows = WriteEvaluation(emptyMap())
        val saving = Saving { rows.evaluate(it).refusal ?: Committed }

        withContext(saving) {
            ChooseTarget(grace, alex).remember()
            ChooseTarget(ada, steve).remember()
            ChooseTarget(ada, alex).remember()
        }
        listOf(ada, grace).map { rows.read(chosenTarget(it)) } shouldBe listOf(ChosenTarget(ada, alex), ChosenTarget(grace, alex))

        withContext(saving) { ChooseTarget(ada, null).remember() }
        listOf(ada, grace).map { rows.read(chosenTarget(it)) } shouldBe listOf(null, ChosenTarget(grace, alex))

        shouldThrow<IllegalStateException> { withContext(Saving { Refused("full") }) { ChooseTarget(ada, steve).remember() } }
    }

    test("only the user themself may read or change a choice, and reading has to name exactly them") {
        val asked: List<Map<String, Identity>> =
            listOf(mapOf("user" to ada), emptyMap(), mapOf("user" to grace), mapOf("user" to ada, "other" to ada), mapOf("other" to ada))

        asked.map { OwnRememberedTarget().permits(ada.origin(), it) } shouldBe listOf(true, false, false, false, false)
        OwnRememberedTarget().permits(steve.origin(), mapOf("user" to steve)) shouldBe false

        listOf(ada, grace).map { OwnChosenTarget().permits(ChooseTarget(it, steve), ActionRequest(ada.origin(), it)) } shouldBe
            listOf(true, false)
        OwnChosenTarget().permits(ChooseTarget(steve, alex), ActionRequest(steve.origin(), steve)) shouldBe false
    }
}

private fun user(id: String) = Protagonist(PrincipalId(PrincipalId.USER, id))

private fun Protagonist.origin() = Origin(Session(this, SessionId("tab")), principal)

/** Decides each write of a rule at once with [decide]. */
private class Saving(
    private val decide: (Write) -> Decision,
) : Submissions {
    override suspend fun submit(write: Write): Attempt = decide(write)

    override suspend fun submit(write: GuardedWrite): Decision = error("Choosing guards nothing.")
}
