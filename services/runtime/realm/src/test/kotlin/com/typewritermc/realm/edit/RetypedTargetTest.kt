package com.typewritermc.realm.edit

import com.typewritermc.authoring.edit.expectations
import com.typewritermc.formula.graph.GraphLimits
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.edit.RetypedTarget.deleteTargetAsThePanelSends
import com.typewritermc.realm.edit.RetypedTarget.repliedLinks
import com.typewritermc.realm.edit.RetypedTarget.retypeAsThePanelSends
import com.typewritermc.realm.testing.Blocker
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.blockers
import com.typewritermc.realm.testing.codes
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.textUse
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.type_catalog.DataValue

val RetypedTargetTest by testSuite {
    test("retyping a link's target through a third resource commits with the panel's guards, and the broken link blocks publish") {
        RealmFixture.of(RetypedTarget.catalog, RetypedTarget.seed).use { realm ->
            realm.commit(realm.retypeAsThePanelSends()).shouldBeCommitted()
            realm.blockers() shouldContain Blocker(RetypedTarget.holder.value, "target_resource_type_mismatch")
        }
    }

    test("a link whose target was retyped away from its endpoint's type is absent from the saved state's links") {
        RealmFixture.of(RetypedTarget.catalog, RetypedTarget.seed).use { realm ->
            realm.repliedLinks().map { it.first } shouldContain RetypedTarget.holder
            realm.commit(RetypedTarget.retypeTo(intUse)).shouldBeCommitted()
            realm.repliedLinks().map { it.first } shouldNotContain RetypedTarget.holder
        }
    }

    test("the panel's delete of a target retyped away from its endpoint's type commits, since no judged link restricts it") {
        RealmFixture.of(RetypedTarget.catalog, RetypedTarget.seed).use { realm ->
            realm.commit(RetypedTarget.retypeTo(intUse)).shouldBeCommitted()
            realm.commit(realm.deleteTargetAsThePanelSends()).shouldBeCommitted()
        }
    }

    test("a broken link outside every published unit is a finding on the resource that holds it") {
        RealmFixture.of(RetypedTarget.catalog, RetypedTarget.seed).use { realm ->
            realm.commit(RetypedTarget.retypeTo(intUse)).shouldBeCommitted()
            realm.errorCodesOn(RetypedTarget.holder) shouldBe listOf("target_resource_type_mismatch")
            realm.errorsOn(RetypedTarget.holder).single().primary shouldBe RetypedTarget.holderTarget
        }
    }

    test("a save that changes more link verdicts than the graph logs stores every relation its links now project") {
        // The graph logs one changed verdict, so the retype, which mends both links, outruns the log.
        RealmFixture.surreal(RetypedTarget.catalog, RetypedTarget.retypedAwaySeed, GraphLimits(maxChanges = 1)).use { realm ->
            realm.commit(RetypedTarget.retypeTo(textUse)).shouldBeCommitted()
            realm.relationRows(RetypedTarget.typed).map { it.first to it.second }.toSet() shouldBe
                setOf(RetypedTarget.holder to RetypedTarget.target, RetypedTarget.other to RetypedTarget.target)

            // Clearing a link removes the row it projects.
            realm.commit(EditIntent.createSetValue(at = RetypedTarget.holderTarget, value = DataValue.UNFILLED)).shouldBeCommitted()
            realm.relationRows(RetypedTarget.typed).map { it.first to it.second } shouldBe
                listOf(RetypedTarget.other to RetypedTarget.target)
        }
    }

    test(
        "a save prepared on a state another author has since overtaken is judged against that state, also where it writes what they wrote",
    ) {
        RealmFixture.of(RetypedTarget.catalog, RetypedTarget.seed).use { realm ->
            realm.views.capture().use { loaded ->
                realm
                    .commit(EditIntent.createSetValue(at = RetypedTarget.otherTarget, value = RetypedTarget.linkToTarget))
                    .shouldBeCommitted()
                realm.commit(realm.retypeAsThePanelSends()).shouldBeCommitted()

                // The state the author loaded has the target of the relation's type, so the same link is new to it and broken.
                val save =
                    PreparedEdit(
                        catalog = loaded.root.catalog.generation,
                        expectations = emptyList(),
                        intents =
                            listOf(
                                EditIntent.createSetValue(at = RetypedTarget.otherTarget, value = RetypedTarget.linkToTarget),
                                RetypedTarget.retypeTo(intUse),
                            ),
                    )
                loaded.root
                    .propose(save, GraphOperation.PREVIEW_JUDGE)
                    .shouldBeInstanceOf<Proposal.Refused>()
                    .problems.codes shouldContain "target_resource_type_mismatch"
            }
        }
    }
}
