package com.typewritermc.realm.storage

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.stored.StoredOutcome as WireOutcome

private val ALEX = DataValue.StringValueWrapper("alex")
private val BLAKE = DataValue.StringValueWrapper("blake")

/** What an engine is told about the events of the players it holds. */
val StoredNoticesTest by testSuite {
    test("a player hears of their own changes, and everyone hears of a shared one") {
        val notices = StoredNotices(keys(ALEX, BLAKE), sequence = 4)
        notices.offer(outcome(5, ALEX, refusal = "No coins"))
        notices.offer(outcome(6, owner = null))
        notices.offer(outcome(7, DataValue.StringValueWrapper("elsewhere")))

        notices.told() shouldBe listOf(5L to listOf(ALEX), 6L to listOf(ALEX, BLAKE))
        notices.told().shouldBeEmpty()
    }

    test("nobody hears of a change from before they joined, also not after the engine asks again") {
        val first = StoredNotices(keys(ALEX), sequence = 4)
        first.offer(outcome(4, ALEX))
        first.offer(outcome(5, ALEX))
        val renewed = first.renew(keys(ALEX, BLAKE), sequence = 8)
        renewed.offer(outcome(7, owner = null))
        renewed.offer(outcome(9, owner = null))

        renewed.told() shouldBe listOf(5L to listOf(ALEX), 7L to listOf(ALEX), 9L to listOf(ALEX, BLAKE))
    }
}

private fun keys(vararg owners: DataValue) = owners.mapTo(linkedSetOf()) { it.ownerKey() }

private fun outcome(
    change: Long,
    owner: DataValue?,
    refusal: String? = null,
) = StoredOutcome(change, StoredEvent("entry", owner?.ownerKey()), refusal)

private fun StoredNotices.told() = drain().map { notice: WireOutcome -> notice.change to notice.owners }
