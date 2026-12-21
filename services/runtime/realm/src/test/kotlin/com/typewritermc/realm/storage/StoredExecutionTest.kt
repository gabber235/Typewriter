package com.typewritermc.realm.storage

import com.surrealdb.Surreal
import com.typewritermc.engine.stored.PlaytestContent
import com.typewritermc.engine.stored.SelectPlaytestContent
import com.typewritermc.engine.stored.playtestContent
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.stored.StoredCodec
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue

val StoredExecutionTest by testSuite {
    test("the realm runs a portable transaction and a new view decodes its result") {
        val catalog = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore)).activate("stored")
        catalog.owner.use {
            catalog.lease.use { lease ->
                val codec = StoredCodec(lease.checked, lease.nativeBindings)
                val player = Protagonist(PrincipalId("minecraft", "player"))
                val owner = codec.encode(player).ownerKey()
                Surreal().use { database ->
                    database.openTestDatabase("execution")
                    database.execute(checkNotNull(StoredRepository::class.java.getResource("/schema/realm/stored/stored.surql")).readText())
                    val store = StoredRepository(database)
                    store.publication("published")
                    val owners = mapOf(owner to store.admit(owner))
                    val call = codec.encode(SelectPlaytestContent(player, "book"))
                    val writer = StoredWriter(store)
                    writer.submit(StoredSubmission("engine", 1), "published", owners) {
                        execute(codec, call)
                    } shouldBe Committed
                    val unbound = StoredSubmission("other", 1)
                    writer.submit(unbound, "published", emptyMap()) {
                        execute(codec, call)
                    } shouldBe Refused("Missing owner lifetime")
                    val removed = StoredSubmission("other", 2)
                    writer.submit(removed, "published", owners) {
                        execute(codec, DataValue.UNFILLED)
                    } shouldBe Refused("Stored operation is unavailable")
                    store.decision(removed) shouldBe Refused("Stored operation is unavailable")
                    val address = codec.wire(playtestContent(player).place).address()
                    val data = DataValue.serializer.fromJson(checkNotNull(store.get(address)))
                    codec.record(data) shouldBe PlaytestContent(player, "book")
                }
            }
        }
    }
}
