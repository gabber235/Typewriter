package com.typewritermc.realm.checking

import com.typewritermc.realm.edit.PAIR_FIRST
import com.typewritermc.realm.edit.chainCatalog
import com.typewritermc.realm.edit.chainOf
import com.typewritermc.realm.edit.link
import com.typewritermc.realm.edit.node
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.measuredCommit
import com.typewritermc.realm.testing.startMeasuring
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.kernel.v1.resource_id.ResourceId

val CheckPassCostTest by testSuite {
    test("the check pass after a resource is added under a chain's leaf reads what the commit changed, the same at any chain length") {
        val reads =
            listOf(100, 400).map { size ->
                val (chain, seed) = chainOf(size)
                RealmFixture.of(chainCatalog(), seed).use { realm ->
                    realm.startMeasuring()
                    realm
                        .measuredCommit(
                            "added under the leaf of $size",
                            EditIntent.createCreateResource(
                                id = ResourceId(value = "child"),
                                record = node(first = link(PAIR_FIRST, chain.first())),
                            ),
                        ).passWork.read
                }
            }
        reads[1] shouldBe reads[0]
    }
}
