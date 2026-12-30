package com.typewritermc.realm.storage

import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.stored.StoredOutcome as WireOutcome

private val ALEX = DataValue.StringValueWrapper("alex")
private val BLAKE = DataValue.StringValueWrapper("blake")

/** What an engine is told about the events of the players it holds. */
val StoredNoticesTest by testSuite {
    test("each player hears of their own changes, and nobody of those of a player elsewhere") {
        val notices = StoredNotices(keys(ALEX, BLAKE), sequence = 4)
        notices.offer(outcome(5, ALEX, refusal = "No coins"))
        notices.offer(outcome(6, BLAKE))
        notices.offer(outcome(7, DataValue.StringValueWrapper("elsewhere")))

        notices.told() shouldBe listOf(5L to ALEX, 6L to BLAKE)
        notices.told().shouldBeEmpty()
    }

    test("nobody hears of a change from before they joined, also not after the engine asks again") {
        val first = StoredNotices(keys(ALEX), sequence = 4)
        first.offer(outcome(4, ALEX))
        first.offer(outcome(5, ALEX))
        val renewed = first.renew(keys(ALEX, BLAKE), sequence = 8)
        for (change in listOf(7L, 9L)) {
            renewed.offer(outcome(change, ALEX))
            renewed.offer(outcome(change, BLAKE))
        }

        renewed.told() shouldBe listOf(5L to ALEX, 7L to ALEX, 9L to ALEX, 9L to BLAKE)
    }
}

private fun keys(vararg owners: DataValue) = owners.mapTo(linkedSetOf()) { it.ownerKey() }

private fun outcome(
    change: Long,
    owner: DataValue,
    refusal: String? = null,
) = StoredOutcome(change, StoredEvent.ForPlayer(ResourceIdentity<Resource>(ResourceId("entry")), owner.ownerKey()), refusal)

private fun StoredNotices.told() = drain().map { notice: WireOutcome -> notice.change to notice.owner }
