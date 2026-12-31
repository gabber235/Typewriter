package com.typewritermc.engine.stored

import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.EventKey
import com.typewritermc.stored.Added
import com.typewritermc.stored.Because
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Removed
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredSubscription
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.stored.KeptByReset
import skirout.editor.v1.stored.PurgeStoredResponse
import skirout.editor.v1.stored.StoredKeyValue
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue

val StoredTrackingTest by testSuite {
    test("admission waits for an authoritative owner token after an empty initial follow") {
        val owner = DataValue.StringValueWrapper("player")
        val missing = StoredView(emptyMap(), emptyMap(), 0, true, StoredDemand(owners = setOf(owner)))
        val present = missing.copy(lifetimes = mapOf(owner to "admitted"))
        val views = kotlinx.coroutines.flow.flowOf(missing, present.copy(ready = false), present)
        views.awaitAdmission(owner) shouldBe present
    }

    test("a live member follows a group row through any matching role exactly once") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val player = protagonist("member")
        val subscription = StoredSubscription("pair")
        val key = EventKey(player, subscription)
        val row = PlaytestContent(player, "record")
        val one = codec.wire(playtestContent(player).place)
        val member = one.keys.single()
        val second = member.copy(role = "other")
        val group =
            member.copy(value = StoredKeyValue.GroupWrapper(listOf(codec.encode(player))))
        val pair = one.copy(keys = listOf(group, second))
        covers(one, pair) shouldBe true
        val queries = setOf(one, one.copy(keys = listOf(second)))
        val view = StoredView(mapOf(pair to codec.encode(row)), emptyMap(), 0, true, StoredDemand(queries))
        val tracking = StoredTracking(subscription)
        tracking.advance(key, codec, view, queries).size shouldBe 1
        tracking.close(key).size shouldBe 1
    }

    test("a reset waits for the replacement lifetime and forget waits for confirmed absence") {
        val owner = DataValue.StringValueWrapper("alex")
        val before =
            skirout.editor.v1.stored
                .StoredLifetime(owner = owner, token = "previous")
        val missing = StoredView(emptyMap(), emptyMap(), 0, true, StoredDemand(owners = setOf(owner)))
        val reset =
            skirout.editor.v1.stored.PurgeKind
                .ResetWrapper(skirout.editor.v1.stored.WhenRefused.BLOCK)
        val forget = skirout.editor.v1.stored.PurgeKind.FORGET
        missing.copy(ready = false).observedPurge(before, forget) shouldBe false
        missing.copy(demand = StoredDemand()).observedPurge(before, forget) shouldBe false
        missing.observedPurge(before, forget) shouldBe true
        missing.observedPurge(before, reset) shouldBe false
        missing.copy(lifetimes = mapOf(owner to "previous")).observedPurge(before, reset) shouldBe false
        missing.copy(lifetimes = mapOf(owner to "renewed")).observedPurge(before, reset) shouldBe true
    }

    test("a reset that is blocked is refused with everything that blocks it") {
        val place = StoredPlace.partial()
        val blockers = listOf("XP is earned", "Stats stay", "XP is earned").map { KeptByReset(place = place, message = it) }
        PurgeStoredResponse.BlockedWrapper(blockers).decision() shouldBe Refused("XP is earned; Stats stay")
        PurgeStoredResponse.PurgedWrapper(blockers).decision() shouldBe Committed
    }

    test("a missing snapshot and pending work preserve tracking until an authoritative answer") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val player = protagonist("player")
        val place = codec.wire(playtestContent(player).place)
        val subscription = StoredSubscription("content")
        val key = EventKey(player, subscription)
        val tracking = StoredTracking(subscription)
        val first = PlaytestContent(player, "one")
        val second = PlaytestContent(player, "two")
        val row = StoredView(mapOf(place to codec.encode(first)), emptyMap(), 0, true, StoredDemand(setOf(place)))
        tracking.advance(key, codec, row, setOf(place)) shouldBe listOf(Added(subscription, player, first, Because.Tracking))
        tracking.advance(key, codec, row.copy(ready = false, values = emptyMap()), setOf(place)) shouldBe emptyList()
        tracking.advance(key, codec, row.copy(pending = setOf(place), values = emptyMap()), setOf(place)) shouldBe emptyList()
        tracking.advance(key, codec, row.copy(values = mapOf(place to codec.encode(second))), setOf(place)) shouldBe
            listOf(Changed(subscription, player, first, second))
        tracking.close(key) shouldBe listOf(Removed(subscription, player, second, Because.Tracking))
        tracking.close(key) shouldBe emptyList()
    }
}
