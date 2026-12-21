package com.typewritermc.realm.storage

import com.surrealdb.Surreal
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.stored.Committed
import com.typewritermc.stored.StoredCodec
import com.typewritermc.testing.routes.FixtureBalance
import com.typewritermc.testing.routes.FixtureGiven
import com.typewritermc.testing.routes.FixtureOwed
import com.typewritermc.testing.routes.fixtureBalance
import com.typewritermc.testing.routes.fixtureGiven
import com.typewritermc.testing.routes.fixtureOwed
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.type_catalog.DataValue

val StoredRuleRuntimeTest by testSuite {
    test("a discovered stored rule maintains an offline reward and retires it when fulfilled or its receiver disappears") {
        val active = RealmCatalog(artifacts = listOf(RealmCatalog.engineCore, RealmCatalog.extension("route-fixtures", FixtureBalance::class))).activate("stored-rules")
        active.owner.use {
            active.lease.use { lease ->
                val codec = StoredCodec(lease.checked, lease.nativeBindings)
                val player = Protagonist(PrincipalId("minecraft", "offline"))
                val owner = codec.encode(player).ownerKey()
                Surreal().use { database ->
                    database.openTestDatabase("stored_rules")
                    database.execute(checkNotNull(StoredRepository::class.java.getResource("/schema/realm/stored/stored.surql")).readText())
                    val store = StoredRepository(database)
                    store.publication("publication")
                    val owners = mapOf(owner to store.admit(owner))
                    val balance = codec.wire(fixtureBalance(player).place).address()
                    val given = codec.wire(fixtureGiven(player).place).address()
                    val owed = codec.wire(fixtureOwed(player).place).address()
                    StoredRuleRuntime(store, lease as RealmCatalogLease).use { runtime ->
                    runtime.install("publication")
                    suspend fun drain() = withTimeout(5_000) { while (runtime.step()) Unit }
                    val initial = store.view("publication", owners)
                    initial.set(balance, DataValue.serializer.toJson(codec.encode(FixtureBalance(player, 10))))
                    store.commit(StoredSubmission("engine", 1), initial.result()) shouldBe StoredCommit.Decided(Committed)
                    drain()
                    codec.record(DataValue.serializer.fromJson(checkNotNull(store.get(owed)))) shouldBe FixtureOwed(player)
                    val openings = codec.wire(com.typewritermc.testing.routes.fixtureOpenings(player).place).address()
                    codec.record(DataValue.serializer.fromJson(checkNotNull(store.get(openings)))) shouldBe
                        com.typewritermc.testing.routes.FixtureOpenings(player, 1)
                    val claim = store.view("publication", owners)
                    claim.set(given, DataValue.serializer.toJson(codec.encode(FixtureGiven(player))))
                    store.commit(StoredSubmission("engine", 2), claim.result()) shouldBe StoredCommit.Decided(Committed)
                    drain()
                    store.get(owed) shouldBe null
                    val clear = store.view("publication", owners)
                    clear.set(given, null)
                    store.commit(StoredSubmission("engine", 3), clear.result()) shouldBe StoredCommit.Decided(Committed)
                    drain()
                    codec.record(DataValue.serializer.fromJson(checkNotNull(store.get(owed)))) shouldBe FixtureOwed(player)
                    val retire = store.view("publication", owners)
                    retire.set(balance, null)
                    store.commit(StoredSubmission("engine", 4), retire.result()) shouldBe StoredCommit.Decided(Committed)
                    drain()
                    store.get(owed) shouldBe null
                    }
                }
            }
        }
    }
}
