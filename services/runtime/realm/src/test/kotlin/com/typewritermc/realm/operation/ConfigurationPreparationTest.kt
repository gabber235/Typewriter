package com.typewritermc.realm.operation

import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.patch
import com.typewritermc.authoring.root
import com.typewritermc.authoring.x
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.configurations.ConfigurationSet
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.configurations.configured
import com.typewritermc.configurations.realmConfiguration
import com.typewritermc.events.PriorityDefinition
import com.typewritermc.events.priority
import com.typewritermc.formula.values.ConfigurationSources
import com.typewritermc.library.LibraryDefinition
import com.typewritermc.library.TagDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.edit.WorkingViewEditContext
import com.typewritermc.realm.edit.layer
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.routes.operations
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.itemIds
import com.typewritermc.realm.testing.operationPreparation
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
import skirout.editor.v1.resource_operations.AuthoringAction
import skirout.editor.v1.resource_operations.AuthoringActionResult
import skirout.editor.v1.resource_operations.ConfigurationChange
import skirout.editor.v1.resource_operations.OperationResourceUpsert
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

val ConfigurationPreparationTest by testSuite {
    val style = GraphPlacementDefinition
    val catalog = RealmCatalog(uses = mapOf("layout" to LibraryDefinition.configured(style)))
    val x = ValuePath.root.field("x")
    val four = DataValue.IntegerWrapper("4")

    test("an inspector creates one sparse local set and reuses it until the last reset") {
        RealmFixture.core(catalog = catalog).use { realm ->
            val owner = realm.singleOf(LibraryDefinition.id)
            val section = realm.singleOf(ConfigurationsDefinition.id)
            val driver = realm.operations
            val change =
                AuthoringAction.createConfiguration(
                    style = style.appliedRecord,
                    field = x,
                    change = ConfigurationChange.SetWrapper(four),
                )
            val request = driver.action(change, owner)
            val unavailable =
                AuthoringAction.createConfiguration(
                    style = TagDefinition.appliedRecord,
                    field = x,
                    change = ConfigurationChange.SetWrapper(four),
                )
            driver.routes.prepare(request.copy(action = unavailable)).shouldBeInstanceOf<AuthoringActionResult.InvalidErrorWrapper>()
            val wrongType =
                AuthoringAction.createConfiguration(
                    style = style.appliedRecord,
                    field = x,
                    change = ConfigurationChange.SetWrapper(DataValue.StringValueWrapper("bad")),
                )
            val unknownField =
                AuthoringAction.createConfiguration(
                    style = style.appliedRecord,
                    field = ValuePath.root.field("name"),
                    change = ConfigurationChange.SetWrapper(four),
                )
            for (invalid in listOf(wrongType, unknownField)) {
                driver.routes.prepare(request.copy(action = invalid)).shouldBeInstanceOf<AuthoringActionResult.InvalidErrorWrapper>()
            }
            driver.commit(request)
            val id = realm.singleOf(ConfigurationSetDefinition.id)
            realm.resources
                .getValue(section)
                .itemIds("sets")
                .size shouldBe 1
            val at = ValueLocation.of(id).field("values")
            realm.views.read { it.facts.value(at.field("x")) } shouldBe four
            realm.views.read { it.facts.value(at.field("y")) } shouldBe null
            realm
                .operate(
                    listOf(owner),
                ) { configure(style.appliedRecord, x, ConfigurationChange.SetWrapper(DataValue.IntegerWrapper("9"))) }
                .shouldBeCommitted()
            realm.singleOf(ConfigurationSetDefinition.id) shouldBe id
            realm.operate(listOf(owner)) { configure(style.appliedRecord, x, ConfigurationChange.UNSET) }.shouldBeCommitted()
            realm.resources.containsKey(id) shouldBe false
        }
    }

    test("an empty book can pin a declared default for future entries") {
        RealmFixture.core(catalog = routeFixtureCatalog).use { realm ->
            val book = realm.withSetup(setup("book") { library { books.book("story") { handle } } })
            val zero = DataValue.IntegerWrapper("0")
            val pin =
                AuthoringAction.createConfiguration(
                    style = PriorityDefinition.appliedRecord,
                    field = ValuePath.root.field("priority"),
                    change = ConfigurationChange.PinWrapper(zero),
                )
            val driver = realm.operations
            driver.commit(driver.action(pin, book.id.toSkir()))
            val at = ValueLocation.of(realm.singleOf(ConfigurationSetDefinition.id)).field("values").field("priority")
            realm.views.read { it.facts.value(at) } shouldBe zero
        }
    }

    test("a book cannot override a style visible only to a realm handler") {
        val handlers = RealmCatalog(uses = mapOf("global" to realmConfiguration(style)))
        RealmFixture.core(catalog = handlers).use { realm ->
            val book = realm.withSetup(setup("book") { library { books.book("story") { handle } } })
            val change =
                AuthoringAction.createConfiguration(
                    style = style.appliedRecord,
                    field = x,
                    change = ConfigurationChange.SetWrapper(four),
                )
            val driver = realm.operations
            driver.routes.prepare(driver.action(change, book.id.toSkir())).shouldBeInstanceOf<AuthoringActionResult.InvalidErrorWrapper>()
        }
    }

    test("a nested first write opens only the required patch and the last reset removes it") {
        val tags = RealmCatalog(uses = mapOf("tags" to LibraryDefinition.configured(TagDefinition)))
        RealmFixture.core(catalog = tags).use { realm ->
            val owner = realm.singleOf(LibraryDefinition.id)
            val path = ValuePath.root.field("placement").field("x")
            realm
                .operate(
                    listOf(owner),
                ) { configure(TagDefinition.appliedRecord, path, ConfigurationChange.SetWrapper(four)) }
                .shouldBeCommitted()
            val id = realm.singleOf(ConfigurationSetDefinition.id)
            val at = ValueLocation.of(id).field("values").field("placement")
            realm.views.read { it.facts.value(at.field("x")) } shouldBe four
            realm.views.read { it.facts.value(at.field("y")) } shouldBe null
            realm.operate(listOf(owner)) { configure(TagDefinition.appliedRecord, path, ConfigurationChange.UNSET) }.shouldBeCommitted()
            realm.resources.containsKey(id) shouldBe false
        }
    }

    test("a pin cannot mistake one sparse contribution for the whole effective record") {
        val tags = RealmCatalog(uses = mapOf("tags" to LibraryDefinition.configured(TagDefinition)))
        RealmFixture.core(catalog = tags).use { realm ->
            val owner = realm.singleOf(LibraryDefinition.id)
            val placement = ValuePath.root.field("placement")
            val driver = realm.operations
            val change =
                AuthoringAction.createConfiguration(
                    style = TagDefinition.appliedRecord,
                    field = placement.field("x"),
                    change = ConfigurationChange.SetWrapper(four),
                )
            driver.commit(driver.action(change, owner))
            val at = ValueLocation.of(realm.singleOf(ConfigurationSetDefinition.id)).field("values").field("placement")
            val sparse = realm.views.read { requireNotNull(it.facts.value(at)) }
            val pin =
                AuthoringAction.createConfiguration(
                    style = TagDefinition.appliedRecord,
                    field = placement,
                    change = ConfigurationChange.PinWrapper(sparse),
                )
            driver.routes.prepare(driver.action(pin, owner)).shouldBeInstanceOf<AuthoringActionResult.InvalidErrorWrapper>()
        }
    }

    test("a pin follows the working observation and refuses a stale displayed value") {
        RealmFixture.core(catalog = catalog).use { realm ->
            val owner = realm.singleOf(LibraryDefinition.id)
            val section = realm.singleOf(ConfigurationsDefinition.id)

            fun base(amount: Int) =
                realm.encoder.record(
                    ConfigurationSetDefinition.of(style).typeUse,
                    ConfigurationSet(Ref(section.toResourceId()), "Base", ConfigurationScope.Realm, style.patch { x(amount) }),
                )
            realm.commit { create(com.typewritermc.types.ResourceId("base"), base(4)) }.shouldBeCommitted()
            val id = realm.singleOf(ConfigurationSetDefinition.id)
            val driver = realm.operations

            fun pin(value: DataValue) =
                AuthoringAction.createConfiguration(
                    style = style.appliedRecord,
                    field = x,
                    change = ConfigurationChange.PinWrapper(value),
                )
            val saved = driver.action(pin(four), owner)
            val overlay = saved.context.overlay.copy(upserts = listOf(OperationResourceUpsert(resource = id, content = base(8))))
            val working = saved.copy(context = saved.context.copy(overlay = overlay))
            driver.routes.prepare(working).shouldBeInstanceOf<AuthoringActionResult.InvalidErrorWrapper>()
            driver.routes
                .prepare(
                    working.copy(action = pin(DataValue.IntegerWrapper("8"))),
                ).shouldBeInstanceOf<AuthoringActionResult.PreviewWrapper>()
            realm.singleOf(ConfigurationSetDefinition.id) shouldBe id
        }
    }

    test("a pin prepared from the realm value conflicts if the source changes before save") {
        RealmFixture.core(catalog = catalog).use { realm ->
            val owner = realm.singleOf(LibraryDefinition.id)
            val section = realm.singleOf(ConfigurationsDefinition.id)
            val source = com.typewritermc.types.ResourceId("base")
            val base =
                realm.encoder.record(
                    ConfigurationSetDefinition.of(style).typeUse,
                    ConfigurationSet(Ref(section.toResourceId()), "Base", ConfigurationScope.Realm, style.patch { x(4) }),
                )
            realm.commit { create(source, base) }.shouldBeCommitted()
            val pin =
                realm.views.capture().use { lease ->
                    val edit = WorkingViewEditContext(lease.root, "pin")
                    edit.operationPreparation(listOf(owner)).configure(style.appliedRecord, x, ConfigurationChange.PinWrapper(four))
                    edit.finish()
                }
            val at = ValueLocation.of(realm.singleOf(ConfigurationSetDefinition.id)).field("values").field("x")
            realm.commit(EditIntent.createSetValue(at = at, value = DataValue.IntegerWrapper("8"))).shouldBeCommitted()
            realm.commit(pin).shouldBeInstanceOf<CommitPreparedEditResponse.ConflictErrorWrapper>()
            realm.resources
                .getValue(section)
                .itemIds("sets")
                .size shouldBe 1
            realm
                .operate(listOf(owner)) {
                    configure(style.appliedRecord, x, ConfigurationChange.PinWrapper(four))
                }.shouldBeInstanceOf<CommitPreparedEditResponse.RejectedErrorWrapper>()
            val eight = DataValue.IntegerWrapper("8")
            realm.operate(listOf(owner)) { configure(style.appliedRecord, x, ConfigurationChange.PinWrapper(eight)) }.shouldBeCommitted()
            realm.commit(EditIntent.createSetValue(at = at, value = four)).shouldBeCommitted()
            val chain = realm.views.read { view -> view.read { it.read(ConfigurationSources(section, style.typeUse, owner)) } }
            chain.size shouldBe 2
            chain.last() shouldBe at.resource
            realm.views.read { it.facts.value(at.copy(resource = chain.first())) } shouldBe eight
        }
    }

    test("removing a style takes it from the subject and deletes only what nothing else uses") {
        RealmFixture.core(catalog = routeFixtureCatalog).use { realm ->
            val (story, other) =
                realm.withSetup(setup("books") { library { books.book("story") { handle } to books.book("other") { handle } } })
            val both = ConfigurationScope.Targeted(setOf(Ref(story.id), Ref(other.id)))
            val one = ConfigurationScope.Targeted(setOf(Ref(story.id)))
            val managed = ConfigurationScope.Managed(Ref(story.id))
            for ((name, scope) in mapOf("both" to both, "one" to one, "managed" to managed, "all" to ConfigurationScope.Realm)) {
                realm.commit(*realm.layer(name, scope, PriorityDefinition, PriorityDefinition.patch { priority(3) }).toTypedArray())
                    .shouldBeCommitted()
            }

            suspend fun remove(book: com.typewritermc.types.ResourceId) =
                realm
                    .operate(listOf(book.toSkir())) {
                        configure(PriorityDefinition.appliedRecord, ValuePath.root, ConfigurationChange.REMOVE)
                    }.shouldBeCommitted()

            fun sets() = realm.resources.filterValues { it.configuration.definition == ConfigurationSetDefinition.id }.keys.map { it.value }
            remove(story.id)
            sets() shouldContainExactlyInAnyOrder listOf("both", "all")
            remove(other.id)
            sets() shouldBe listOf("all")
        }
    }
}
