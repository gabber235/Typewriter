package com.typewritermc.realm.edit

import com.typewritermc.authoring.ConcreteRecord
import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.authoring.Patch
import com.typewritermc.authoring.edit.conflicts
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.patch
import com.typewritermc.authoring.root
import com.typewritermc.authoring.x
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.configurations.ConfigurationSet
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ConfigurationSets
import com.typewritermc.configurations.ConfigurationTargets
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.configurations.ManagedConfigurationTargets
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.BookImport
import com.typewritermc.library.Imports
import com.typewritermc.library.LibraryDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.expectRefused
import com.typewritermc.realm.testing.imports
import com.typewritermc.realm.testing.itemIds
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.setup.setup
import com.typewritermc.types.Ref
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

val ManagedConfigurationTest by testSuite {
    test("concurrent first writes create one managed set even with different resource ids") {
        RealmFixture.core().use { realm ->
            val first = realm.prepare(realm.local("first"))
            val second = realm.prepare(realm.local("second"))
            realm.commit(first).shouldBeCommitted()
            realm.commit(second).shouldBeInstanceOf<CommitPreparedEditResponse.ConflictErrorWrapper>()
            realm.resources.containsKey(ResourceId(value = "second")) shouldBe false
        }
    }

    test("a last reset conflicts with a new sibling and deletes the set only after both are reset") {
        RealmFixture.core().use { realm ->
            realm.commit(*realm.local("local").toTypedArray()).shouldBeCommitted()
            val section = realm.singleOf(ConfigurationsDefinition.id)
            val id = ResourceId(value = "local")
            val values = ValueLocation.of(id).field("values")
            val reset = EditIntent.UnsetFieldWrapper(values.field("x"))
            val stale = realm.prepare(listOf(reset))
            realm.commit(EditIntent.createSetValue(at = values.field("y"), value = DataValue.IntegerWrapper("8"))).shouldBeCommitted()
            realm.commit(stale).shouldBeInstanceOf<CommitPreparedEditResponse.ConflictErrorWrapper>()
            realm.commit(reset).shouldBeCommitted()
            realm.resources.containsKey(id) shouldBe true
            realm.commit(EditIntent.UnsetFieldWrapper(values.field("y"))).shouldBeCommitted()
            realm.resources.containsKey(id) shouldBe false
            realm.resources.getValue(section).itemIds("sets") shouldBe emptyList()
        }
    }

    test("a prepared last reset includes the deletion in the preview and guards the whole contribution") {
        RealmFixture.core().use { realm ->
            realm.commit(*realm.local("local").toTypedArray()).shouldBeCommitted()
            val id = ResourceId(value = "local")
            val values = ValueLocation.of(id).field("values")
            val reset =
                realm.views.read { view ->
                    val edit = WorkingViewEditContext(view, "reset")
                    edit.session.append(EditIntent.UnsetFieldWrapper(values.field("x")))
                    edit.finish()
                }
            reset.intents.last() shouldBe EditIntent.createDeleteResource(id = id)
            realm.commit(EditIntent.createSetValue(at = values.field("y"), value = DataValue.IntegerWrapper("8"))).shouldBeCommitted()
            realm.commit(reset).shouldBeInstanceOf<CommitPreparedEditResponse.ConflictErrorWrapper>()
        }
    }

    test("a batch replacing the last field keeps the original set and its position") {
        RealmFixture.core().use { realm ->
            realm.commit(*realm.local("local").toTypedArray()).shouldBeCommitted()
            val section = realm.singleOf(ConfigurationsDefinition.id)
            val before = realm.resources.getValue(section)
            val values = ValueLocation.of(ResourceId(value = "local")).field("values")
            realm
                .commit(
                    EditIntent.UnsetFieldWrapper(values.field("x")),
                    EditIntent.createSetValue(at = values.field("y"), value = DataValue.IntegerWrapper("8")),
                ).shouldBeCommitted()
            realm.resources.getValue(section) shouldBe before
        }
    }

    test("deleting a target removes only its managed set and resetting a reusable set keeps it") {
        RealmFixture.core().use { realm ->
            val book = realm.withSetup(setup("book") { library { books.book("story") { handle } } })
            val targeted = ConfigurationScope.Targeted(setOf(Ref(book.id)))
            realm.commit(*realm.local("reusable", targeted).toTypedArray()).shouldBeCommitted()
            realm.commit(*realm.local("local", ConfigurationScope.Managed(Ref(book.id))).toTypedArray()).shouldBeCommitted()
            val reusable = ResourceId(value = "reusable")
            realm.commit(EditIntent.UnsetFieldWrapper(ValueLocation.of(reusable).field("values").field("x"))).shouldBeCommitted()
            realm.commit(EditIntent.createDeleteResource(id = book.id.toSkir())).shouldBeCommitted()
            realm.resources.containsKey(reusable) shouldBe true
            realm.resources.containsKey(ResourceId(value = "local")) shouldBe false
            realm.resources.getValue(realm.singleOf(ConfigurationsDefinition.id)).itemIds("sets") shouldBe
                listOf(ItemId(value = "reusable"))
        }
    }

    test("a copied book keeps its own configuration and joins what was chosen for the original") {
        RealmFixture.core().use { realm ->
            val book = realm.withSetup(setup("book") { library { books.book("story") { handle } } })
            val targeted = ConfigurationScope.Targeted(setOf(Ref(book.id)))
            val reusable = ResourceId(value = "reusable")
            realm.commit(*realm.local("reusable", targeted).toTypedArray()).shouldBeCommitted()
            realm.commit(realm.imports(reusable, Imports(books = listOf(BookImport(Ref(book.id)))))).shouldBeCommitted()
            realm.commit(*realm.local("local", ConfigurationScope.Managed(Ref(book.id))).toTypedArray()).shouldBeCommitted()
            val before = realm.resources.keys
            lateinit var copy: ResourceId
            realm.operate(listOf(book.id.toSkir())) { copy = duplicate(listOf(book.id)).single().toSkir() }.shouldBeCommitted()

            val own = (realm.resources.keys - before - copy).single()
            realm.views.read { it.facts.value(ValueLocation.of(own).field("values").field("x")) } shouldBe DataValue.IntegerWrapper("4")

            fun targets(
                set: ResourceId,
                relation: RelationId,
            ) = realm.views.read { view -> view.facts.links(set, relation, TraversalDirection.FORWARD).map { it.second } }
            targets(own, ManagedConfigurationTargets.id) shouldBe listOf(copy)
            targets(ResourceId(value = "local"), ManagedConfigurationTargets.id) shouldBe listOf(book.id.toSkir())
            targets(reusable, ConfigurationTargets.id) shouldContainExactlyInAnyOrder listOf(book.id.toSkir(), copy)
            realm.errorCodesOn(reusable) shouldBe emptyList()
            realm.resources
                .getValue(realm.singleOf(ConfigurationsDefinition.id))
                .itemIds("sets")
                .size shouldBe 3
        }
    }

    test("creation without any local assignment is refused") {
        RealmFixture.core().use { realm ->
            realm.expectRefused(*realm.local("empty", empty = true).toTypedArray()).map { it.code } shouldBe
                listOf("empty_managed_configuration")
        }
    }

    test("concurrent resets of the final two fields require a refreshed preview") {
        RealmFixture.core().use { realm ->
            realm.commit(*realm.local("local").toTypedArray()).shouldBeCommitted()
            val id = ResourceId(value = "local")
            val values = ValueLocation.of(id).field("values")
            realm.commit(EditIntent.createSetValue(at = values.field("y"), value = DataValue.IntegerWrapper("8"))).shouldBeCommitted()

            fun reset(field: String) = realm.prepare(listOf(EditIntent.UnsetFieldWrapper(values.field(field))))
            val first = reset("x")
            val second = reset("y")
            realm.commit(first).shouldBeCommitted()
            realm.commit(second).shouldBeInstanceOf<CommitPreparedEditResponse.ConflictErrorWrapper>()
            realm.commit(reset("y")).shouldBeCommitted()
            realm.resources.containsKey(id) shouldBe false
        }
    }

    test("two applied styles can share a target but a scope change cannot claim an occupied style") {
        RealmFixture.core().use { realm ->
            val scope = ConfigurationScope.Managed(Ref(realm.singleOf(LibraryDefinition.id).toResourceId()))
            realm.commit(*realm.local("first", scope).toTypedArray()).shouldBeCommitted()
            val other = realm.layer("other", scope, BookDefinition, BookDefinition.patch { title("Book") })
            realm.commit(*other.toTypedArray()).shouldBeCommitted()
            realm.commit(*realm.local("shared", ConfigurationScope.Realm).toTypedArray()).shouldBeCommitted()
            val managed = requireNotNull(realm.resources.getValue(ResourceId(value = "first")).field("scope"))
            val at = ValueLocation.of(ResourceId(value = "shared")).field("scope")
            realm.expectRefused(EditIntent.createSetValue(at = at, value = managed)).map { it.code } shouldBe
                listOf("duplicate_managed_configuration")
        }
    }

    test("a fresh hand written edit cannot duplicate an existing managed set") {
        RealmFixture.core().use { realm ->
            realm.commit(*realm.local("first").toTypedArray()).shouldBeCommitted()
            realm.expectRefused(*realm.local("second").toTypedArray()).map { it.code } shouldBe listOf("duplicate_managed_configuration")
        }
    }
}

private fun RealmFixture.local(
    name: String,
    scope: ConfigurationScope = ConfigurationScope.Managed(Ref(singleOf(LibraryDefinition.id).toResourceId())),
    empty: Boolean = false,
) = layer(name, scope, GraphPlacementDefinition, GraphPlacementDefinition.patch { if (!empty) x(4) })

/** The edits that save the set [name], which gives [patch] to the [style] in its [scope]. */
internal fun <T> RealmFixture.layer(
    name: String,
    scope: ConfigurationScope,
    style: ConcreteRecord<T>,
    patch: Patch<T>,
): List<EditIntent> {
    val section = singleOf(ConfigurationsDefinition.id)
    val id = ResourceId(value = name)
    val item = ItemId(value = name)
    val record =
        encoder.record(
            ConfigurationSetDefinition.of(style).typeUse,
            ConfigurationSet(
                Ref(section.toResourceId(), ValuePath.root.field("sets").item(item)),
                name,
                scope,
                patch,
            ),
        )
    val link =
        DataValue.createLink(
            endpoint = ConfigurationSets.contract.first.id,
            target = LinkTarget(resource = id, opposite = ValuePath.root.field("section"), inlet = null),
        )
    return listOf(
        EditIntent.createCreateResource(id = id, record = record),
        EditIntent.createInsert(at = ValueLocation.of(section).field("sets"), after = null, item = ListItem(id = item, value = link)),
    )
}
