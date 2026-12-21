package com.typewritermc.engine.stored

import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.EventKey
import com.typewritermc.stored.Added
import com.typewritermc.stored.Because
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Removed
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredSubscription
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val StoredTrackingTest by testSuite {
    test("a reset waits for the replacement lifetime and forget waits for confirmed absence") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val owner = StoredCodec(values.catalog, values.bindings).encode(protagonist("alex"))
        val before = skirout.editor.v1.stored.StoredLifetime(owner = owner, token = "previous")
        val missing = StoredView(emptyMap(), emptyMap(), 0, true, StoredDemand(owners = setOf(owner)))
        val reset = skirout.editor.v1.stored.PurgeKind.RESET
        val forget = skirout.editor.v1.stored.PurgeKind.FORGET
        missing.copy(ready = false).observedPurge(before, forget) shouldBe false
        missing.copy(demand = StoredDemand()).observedPurge(before, forget) shouldBe false
        missing.observedPurge(before, forget) shouldBe true
        missing.observedPurge(before, reset) shouldBe false
        missing.copy(lifetimes = mapOf(owner to "previous")).observedPurge(before, reset) shouldBe false
        missing.copy(lifetimes = mapOf(owner to "renewed")).observedPurge(before, reset) shouldBe true
    }

    test("a missing snapshot and pending work preserve tracking until an authoritative answer") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val player = protagonist("player")
        val place = codec.wire(playtestContent(player).place)
        val subscription = StoredSubscription("bd69f4c15997447c83a5244b3b634e69")
        val key = EventKey(player, subscription)
        val tracking = StoredTracking()
        val first = PlaytestContent(player, "one")
        val second = PlaytestContent(player, "two")
        val row = StoredView(mapOf(place to codec.encode(first)), emptyMap(), 0, true, StoredDemand(setOf(place)))
        tracking.advance(key, codec, row, place) shouldBe listOf(Added(subscription, player, first, Because.Tracking))
        tracking.advance(key, codec, row.copy(ready = false, values = emptyMap()), place) shouldBe emptyList()
        tracking.advance(key, codec, row.copy(pending = setOf(place), values = emptyMap()), place) shouldBe emptyList()
        tracking.advance(key, codec, row.copy(values = mapOf(place to codec.encode(second))), place) shouldBe
            listOf(Changed(subscription, player, first, second))
        tracking.close(key) shouldBe listOf(Removed(subscription, player, second, Because.Tracking))
        tracking.close(key) shouldBe emptyList()
    }
}
