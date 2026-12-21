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
    test("admission waits for an authoritative owner token after an empty initial follow") {
        val owner =
            skirout.editor.v1.type_catalog.DataValue
                .StringValueWrapper("player")
        val missing = StoredView(emptyMap(), emptyMap(), 0, true, StoredDemand(owners = setOf(owner)))
        val present = missing.copy(lifetimes = mapOf(owner to "admitted"))
        val views = kotlinx.coroutines.flow.flowOf(missing, present.copy(ready = false), present)
        views.awaitAdmission(owner) shouldBe present
    }

    test("a live member follows a group row through any matching role exactly once") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val player = protagonist("member")
        val key = EventKey(player, StoredSubscription("pair"))
        val row = PlaytestContent(player, "record")
        val one = codec.wire(playtestContent(player).place)
        val member = one.keys.single()
        val second = member.copy(role = "other")
        val group =
            member.copy(
                owner =
                    skirout.editor.v1.stored.StoredOwner
                        .GroupWrapper(listOf(codec.encode(player))),
            )
        val pair = one.copy(keys = listOf(group, second))
        covers(one, pair) shouldBe true
        val queries = setOf(one, one.copy(keys = listOf(second)))
        val view = StoredView(mapOf(pair to codec.encode(row)), emptyMap(), 0, true, StoredDemand(queries))
        val tracking = StoredTracking()
        tracking.advance(key, codec, view, queries).size shouldBe 1
        tracking.close(key).size shouldBe 1
    }

    test("a reset waits for the replacement lifetime and forget waits for confirmed absence") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val owner = StoredCodec(values.catalog, values.bindings).encode(protagonist("alex"))
        val before =
            skirout.editor.v1.stored
                .StoredLifetime(owner = owner, token = "previous")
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
        tracking.advance(key, codec, row, setOf(place)) shouldBe listOf(Added(subscription, player, first, Because.Tracking))
        tracking.advance(key, codec, row.copy(ready = false, values = emptyMap()), setOf(place)) shouldBe emptyList()
        tracking.advance(key, codec, row.copy(pending = setOf(place), values = emptyMap()), setOf(place)) shouldBe emptyList()
        tracking.advance(key, codec, row.copy(values = mapOf(place to codec.encode(second))), setOf(place)) shouldBe
            listOf(Changed(subscription, player, first, second))
        tracking.close(key) shouldBe listOf(Removed(subscription, player, second, Because.Tracking))
        tracking.close(key) shouldBe emptyList()
    }
    test("variable links ignore initial tracking and interruptions but fire on assignment and clear") {
        val values = FormulaPublication(saidEntry("start")).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val player = protagonist("alex")
        val place = codec.wire(playtestContent(player).place)
        val row = codec.encode(PlaytestContent(player, "one"))
        val empty = StoredView(emptyMap(), emptyMap(), 0, true, StoredDemand(setOf(place)))
        val present = empty.copy(values = mapOf(place to row))
        val tracking = VariableTracking()
        tracking.changed(place, empty) shouldBe false
        tracking.changed(place, present) shouldBe true
        tracking.changed(place, empty.copy(ready = false)) shouldBe false
        tracking.changed(place, empty.copy(pending = setOf(place))) shouldBe false
        tracking.changed(place, present) shouldBe false
        tracking.changed(place, empty) shouldBe true
        VariableTracking().changed(place, present) shouldBe false
    }
}
