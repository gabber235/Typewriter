package com.typewritermc.realm.storage

import com.typewritermc.engine.stored.SelectPlaytestContent
import com.typewritermc.engine.stored.playtestContent
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.stored.Refused
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue

val StoredExecutionTest by testSuite {
    test("unbound and unavailable transactions are refused without storing the selection") {
        val catalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore)).activate("stored")
        catalog.owner.use {
            catalog.lease.use { lease ->
                val codec = StoredCodec(lease.checked, lease.nativeBindings)
                val player = Protagonist(PrincipalId("minecraft", "player"))
                val owner = codec.encode(player).ownerKey()
                storedDatabase("published") { store ->
                    val owners = mapOf(owner to store.admit(owner))
                    val call = codec.encode(SelectPlaytestContent(player, "book"))
                    val writer = StoredWriter(store)
                    val unbound = StoredSubmission("other", 1)
                    writer.submit(unbound, "published", emptyMap()) {
                        execute(codec, call, WriteRun.first())
                    } shouldBe Refused("Missing owner lifetime")
                    val removed = StoredSubmission("other", 2)
                    writer.submit(removed, "published", owners) {
                        execute(codec, DataValue.UNFILLED, WriteRun.first())
                    } shouldBe Refused("Stored operation is unavailable")
                    store.decision(removed) shouldBe Refused("Stored operation is unavailable")
                    val address = codec.wire(playtestContent(player).place).address()
                    store.get(address) shouldBe null
                }
            }
        }
    }
}
