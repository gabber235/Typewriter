package com.typewritermc.realm.storage

import com.typewritermc.authoring.root
import com.typewritermc.stored.owners
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.stored.StoredKey
import skirout.editor.v1.stored.StoredKeyValue
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValuePath

val StoredWireTest by testSuite {
    test("canonical addresses preserve role and distinguish a single owner from a group with one member") {
        val member = DataValue.StringValueWrapper("one")
        val key = StoredKey(role = "owner", value = StoredKeyValue.OneWrapper(member))
        val group = StoredKey(role = "owner", value = StoredKeyValue.GroupWrapper(listOf(member)))

        fun place(role: StoredKey) =
            StoredPlace(
                declaration = StoredDeclaration.DeclaredWrapper("coins"),
                keys = listOf(role),
                path = ValuePath.root,
                holding = null,
            )
        place(key).address().wire() shouldBe place(key)
        place(group).address().wire() shouldBe place(group)
        val mixed = place(key).copy(keys = listOf(group.copy(role = "friends"), key))
        mixed.address().wire() shouldBe mixed
        (place(key).address() == place(group).address()) shouldBe false
    }

    test("a key that owns nothing is no owner of its row, also beside one that does") {
        val name = StoredKey(role = "name", value = StoredKeyValue.PlainWrapper(DataValue.StringValueWrapper("Red")))
        val leader = StoredKey(role = "leader", value = StoredKeyValue.OneWrapper(DataValue.StringValueWrapper("one")))
        val place =
            StoredPlace(
                declaration = StoredDeclaration.DeclaredWrapper("clan"),
                keys = listOf(leader, name),
                path = ValuePath.root,
                holding = null,
            )
        place.address().wire() shouldBe place
        place.address().owners shouldBe setOf(DataValue.StringValueWrapper("one").ownerKey())
        place.owners shouldBe listOf(DataValue.StringValueWrapper("one"))
        val owned = name.copy(value = StoredKeyValue.OneWrapper(DataValue.StringValueWrapper("Red")))
        (place.copy(keys = listOf(name)).address() == place.copy(keys = listOf(owned)).address()) shouldBe false
        StoredQuery("clan", mapOf("pname" to setOf(DataValue.StringValueWrapper("Red").ownerKey()))).let {
            place.address().bindings.containsAll(it.bindings) shouldBe true
        }
    }

    test("a single member selects groups containing it without broadening exact group keys") {
        val group = StoredAddress("friendship", mapOf("gpair" to setOf("first", "second")))
        val member = StoredQuery("friendship", mapOf("1pair" to setOf("first")))
        member.matches(group) shouldBe true
        group.bindings.containsAll(member.bindings) shouldBe true
        StoredQuery("friendship", mapOf("1pair" to setOf("third"))).matches(group) shouldBe false
        StoredQuery("friendship", mapOf("gpair" to setOf("first"))).matches(group) shouldBe false
    }

    test("a follower sequences its own batches and removes rows even when the realm journal advanced several times") {
        val place =
            StoredPlace(
                declaration = StoredDeclaration.DeclaredWrapper("coins"),
                keys = emptyList(),
                path = ValuePath.root,
                holding = null,
            )
        val value = DataValue.serializer.toJson(DataValue.StringValueWrapper("coin"))
        val first = StoredSnapshot("stream", 10, 0, mapOf(place.address() to value), emptyMap())
        val follower = StoredStream("engine", first)
        val snapshot = follower.snapshot()
        snapshot.changes.single().place shouldBe place
        // A step that waits for a change waits for the number in the journal of the realm.
        snapshot.seen shouldBe 10L
        val changed = follower.advance(first.copy(sequence = 14, prefix = 3, rows = emptyMap()))
        changed.sequence shouldBe snapshot.sequence + 1
        changed.seen shouldBe 14L
        changed.changes.single().value shouldBe null
        changed.decidedThrough shouldBe 3L
        val heartbeat = follower.advance(first.copy(sequence = 14, prefix = 3, rows = emptyMap()))
        heartbeat.sequence shouldBe changed.sequence + 1
        heartbeat.changes shouldBe emptyList()
        val pending = first.copy(sequence = 15, prefix = 3, rows = emptyMap(), pending = setOf(place.address()))
        follower
            .advance(pending)
            .changes
            .single()
            .pending shouldBe true
        val retired = follower.advance(pending.copy(sequence = 16, pending = emptySet())).changes.single()
        retired.pending shouldBe false
        retired.value shouldBe null
    }
}
