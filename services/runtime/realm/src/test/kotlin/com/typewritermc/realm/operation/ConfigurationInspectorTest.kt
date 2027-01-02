package com.typewritermc.realm.operation

import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.patch
import com.typewritermc.authoring.root
import com.typewritermc.authoring.width
import com.typewritermc.authoring.x
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.configurations.ConfigurationSet
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.ConfigurationsDefinition
import com.typewritermc.configurations.configured
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.LibraryDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.realm.routes.operations
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.publicationBlockers
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.setup.setup
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.capability.InvocationId
import skirout.editor.v1.presentation.PresentationPartId
import skirout.editor.v1.resource_operations.AuthoringAction
import skirout.editor.v1.resource_operations.AuthoringActionResult
import skirout.editor.v1.resource_operations.ConfigurationChange
import skirout.editor.v1.resource_operations.InspectResourceRequest
import skirout.editor.v1.resource_operations.InspectResourceResult
import skirout.editor.v1.resource_operations.InspectorWriter
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

val ConfigurationInspectorTest by testSuite {
    val style = GraphPlacementDefinition
    val use = LibraryDefinition.configured(style)
    val catalog = RealmCatalog(uses = mapOf("first" to use, "second" to LibraryDefinition.configured(style)))
    val x = ValuePath.root.field("x")

    test("an independent inspector contribution reads the working title without granting edits") {
        RealmFixture.core().use { realm ->
            val book =
                realm.withSetup(
                    setup("book") {
                        library {
                            books.book("story") {
                                title("Saved")
                                handle
                            }
                        }
                    },
                )
            val id = book.id.toSkir()
            val part = PresentationPartId(owner = LibraryDefinition.id, name = "summary")
            val title = ValuePath.root.field("title")
            val summary =
                InspectorContribution(part) { view, subject, _ ->
                    listOf(view.readOnlySection(part, subject, listOf(title)))
                }
            val runtime = ResourceOperationRuntime(realm.views, listOf(summary))
            val saved = realm.resources.getValue(id)
            val draft = DataValue.StringValueWrapper("Draft")
            val changed = saved.copy(fields = saved.fields.map { if (it.name == "title") it.copy(value = draft) else it })
            val working = WorkingObservation(realm.views.read { it.observationId }, mapOf(id to changed))
            val section = runtime.inspect(id, realm.views.read { it.catalog.generation }, working).single()
            section.id.part shouldBe part
            section.id.subjectType shouldBe BookDefinition.appliedRecord
            section.writer shouldBe InspectorWriter.READ_ONLY
            section.fields
                .single()
                .layers
                .single()
                .value shouldBe draft
            section.fields.single().canPin shouldBe false
            realm.resources.getValue(id) shouldBe saved
        }
    }

    test("the realm can create a named set for a consumer style without creating a local override") {
        RealmFixture.core(catalog = catalog).use { realm ->
            val owner = realm.singleOf(LibraryDefinition.id)
            val section = realm.singleOf(ConfigurationsDefinition.id)
            val runtime = ResourceOperationRuntime(realm.views)
            val generation = realm.views.read { it.catalog.generation }
            val driver = realm.operations

            fun inspect(id: skirout.kernel.v1.resource_id.ResourceId) =
                runtime.inspect(id, generation, WorkingObservation(realm.views.read { it.observationId })).single()

            val available =
                runtime
                    .inspect(section, generation, WorkingObservation(realm.views.read { it.observationId }))
                    .single { it.id.subjectType == style.appliedRecord }
            available.id.subjectType shouldBe style.appliedRecord
            available.sources shouldBe emptyList()
            val create =
                AuthoringAction.createConfiguration(
                    style = available.id.subjectType,
                    field = ValuePath.root,
                    change = ConfigurationChange.createNewSet(name = "Realm layout", realm = true),
                )
            driver.commit(driver.action(create, section))
            val shared = realm.singleOf(ConfigurationSetDefinition.id)
            inspect(owner).sources shouldBe listOf(shared)
            inspect(owner).local shouldBe null
            inspect(shared).fields.single { it.path == x }.layers shouldBe emptyList()
        }
    }

    test("a new set goes last, applies nowhere until it has targets, and needs a name") {
        RealmFixture.core(catalog = catalog).use { realm ->
            val owner = realm.singleOf(LibraryDefinition.id)
            val section = realm.singleOf(ConfigurationsDefinition.id)
            val driver = realm.operations

            fun create(
                name: String,
                everywhere: Boolean,
                subject: skirout.kernel.v1.resource_id.ResourceId = section,
            ) = driver
                .action(
                    AuthoringAction.createConfiguration(
                        style = style.appliedRecord,
                        field = ValuePath.root,
                        change = ConfigurationChange.createNewSet(name = name, realm = everywhere),
                    ),
                    subject,
                ).let { it.copy(invocation = it.invocation.copy(invocationId = InvocationId(value = name))) }
            driver.commit(create("First", true))
            val first = realm.singleOf(ConfigurationSetDefinition.id)
            driver.commit(create("Second", true))
            driver.commit(create("Nowhere", false))
            val sources =
                ResourceOperationRuntime(realm.views)
                    .inspect(owner, realm.views.read { it.catalog.generation }, WorkingObservation(realm.views.read { it.observationId }))
                    .single()
                    .sources
            sources.size shouldBe 2
            sources.first() shouldBe first
            driver.routes.prepare(create(" ", true)).shouldBeInstanceOf<AuthoringActionResult.InvalidErrorWrapper>()
            driver.routes.prepare(create("Elsewhere", true, owner)).shouldBeInstanceOf<AuthoringActionResult.InvalidErrorWrapper>()
        }
    }

    test("a style's field rule reports an invalid override and ignores the fields it omits") {
        RealmFixture.core(catalog = catalog).use { realm ->
            val section = realm.singleOf(ConfigurationsDefinition.id)
            val shared = ResourceId("shared")

            fun set(width: Int) =
                realm.encoder.record(
                    ConfigurationSetDefinition.of(style).typeUse,
                    ConfigurationSet(Ref(section.toResourceId()), "Shared", ConfigurationScope.Realm, style.patch { width(width) }),
                )
            realm.commit { create(shared, set(0)) }.shouldBeCommitted()
            val problem = realm.publicationBlockers().single { it.primary?.resource == shared.toSkir() }
            problem.primary?.path shouldBe ValuePath.root.field("values").field("width")

            val width = ValueLocation(resource = shared.toSkir(), path = ValuePath.root.field("values").field("width"))
            realm.commit(EditIntent.createSetValue(at = width, value = DataValue.IntegerWrapper("2"))).shouldBeCommitted()
            realm.publicationBlockers().filter { it.primary?.resource == shared.toSkir() } shouldBe emptyList()
        }
    }

    test("editing a named set changes all its consumers and clearing it keeps the set") {
        RealmFixture.core(catalog = catalog).use { realm ->
            val owner = realm.singleOf(LibraryDefinition.id)
            val section = realm.singleOf(ConfigurationsDefinition.id)
            val shared = ResourceId("shared")
            val base =
                realm.encoder.record(
                    ConfigurationSetDefinition.of(style).typeUse,
                    ConfigurationSet(Ref(section.toResourceId()), "Shared", ConfigurationScope.Realm, style.patch { x(4) }),
                )
            realm.commit { create(shared, base) }.shouldBeCommitted()
            val runtime = ResourceOperationRuntime(realm.views)
            val generation = realm.views.read { it.catalog.generation }
            val driver = realm.operations

            fun inspect(id: skirout.kernel.v1.resource_id.ResourceId) =
                runtime.inspect(id, generation, WorkingObservation(realm.views.read { it.observationId })).single()

            fun action(change: ConfigurationChange) =
                driver.action(AuthoringAction.createConfiguration(style = style.appliedRecord, field = x, change = change), shared.toSkir())

            inspect(shared.toSkir()).local shouldBe shared.toSkir()
            val nine = DataValue.IntegerWrapper("9")
            driver.commit(action(ConfigurationChange.SetWrapper(nine)))
            inspect(owner)
                .fields
                .single { it.path == x }
                .layers
                .single()
                .value shouldBe nine
            driver.commit(action(ConfigurationChange.UNSET))
            inspect(shared.toSkir()).fields.single { it.path == x }.layers shouldBe emptyList()
            inspect(owner).sources shouldBe listOf(shared.toSkir())
        }
    }

    test("a local field shows the masked shared source that a reset reveals") {
        RealmFixture.core(catalog = catalog).use { realm ->
            val owner = realm.singleOf(LibraryDefinition.id)
            val section = realm.singleOf(ConfigurationsDefinition.id)
            val shared = ResourceId("shared")
            val base =
                realm.encoder.record(
                    ConfigurationSetDefinition.of(style).typeUse,
                    ConfigurationSet(Ref(section.toResourceId()), "Shared", ConfigurationScope.Realm, style.patch { x(4) }),
                )
            realm.commit { create(shared, base) }.shouldBeCommitted()
            val driver = realm.operations

            fun action(change: ConfigurationChange) =
                driver.action(AuthoringAction.createConfiguration(style = style.appliedRecord, field = x, change = change), owner)
            val nine = DataValue.IntegerWrapper("9")
            driver.commit(action(ConfigurationChange.SetWrapper(nine)))

            fun request(): InspectResourceRequest {
                val reset = action(ConfigurationChange.UNSET)
                return InspectResourceRequest(
                    subject = owner,
                    catalog = reset.invocation.catalog,
                    context = reset.context,
                    revision = 7,
                    expand = null,
                )
            }
            val before = request()
            val result =
                driver.routes
                    .inspect(before)
                    .shouldBeInstanceOf<InspectResourceResult.ResolvedWrapper>()
                    .value
            result.revision shouldBe 7
            val panel = result.sections.single()
            val field = panel.fields.single { it.path == x }
            field.layers.map { it.value } shouldBe listOf(nine, DataValue.IntegerWrapper("4"))
            field.layers.map { it.owner } shouldBe listOf(owner, null)
            field.layers
                .first()
                .at
                ?.resource shouldBe panel.local
            field.layers
                .last()
                .at
                ?.resource shouldBe shared.toSkir()
            driver.commit(action(ConfigurationChange.UNSET))
            driver.routes.inspect(before).shouldBeInstanceOf<InspectResourceResult.StaleObservationErrorWrapper>()
            val after =
                driver.routes
                    .inspect(request())
                    .shouldBeInstanceOf<InspectResourceResult.ResolvedWrapper>()
                    .value.sections
                    .single()
            after.id shouldBe panel.id
            after.local shouldBe null
            after.fields
                .single { it.path == x }
                .layers
                .single() shouldBe field.layers.last()
        }
    }

    test("an external section tracks the working subject and keeps one row per applied style and field") {
        RealmFixture.core(catalog = catalog).use { realm ->
            val owner = realm.singleOf(LibraryDefinition.id)
            val section = realm.singleOf(ConfigurationsDefinition.id)
            val runtime = ResourceOperationRuntime(realm.views)
            val generation = realm.views.read { it.catalog.generation }
            val empty = WorkingObservation(realm.views.read { it.observationId })
            val initial = runtime.inspect(owner, generation, empty).single()
            initial.id.subjectType shouldBe style.appliedRecord
            initial.sources shouldBe emptyList()
            val row = initial.fields.single { it.path == x }
            row.layers shouldBe emptyList()
            val shared = ResourceId("base")

            fun base(amount: Int) =
                realm.encoder.record(
                    ConfigurationSetDefinition.of(style).typeUse,
                    ConfigurationSet(Ref(section.toResourceId()), "Shared", ConfigurationScope.Realm, style.patch { x(amount) }),
                )
            realm.commit { create(shared, base(4)) }.shouldBeCommitted()
            shouldThrow<StaleOperationObservation> { runtime.inspect(owner, generation, empty) }
            val saved = WorkingObservation(realm.views.read { it.observationId })
            val working = saved.copy(upserts = mapOf(shared.toSkir() to base(8)))

            fun inspect(context: WorkingObservation) =
                runtime
                    .inspect(owner, generation, context)
                    .single()
                    .fields
                    .single { it.path == x }
            inspect(working).layers.single().value shouldBe DataValue.IntegerWrapper("8")
            inspect(saved).layers.single().value shouldBe DataValue.IntegerWrapper("4")
            inspect(working)
                .layers
                .single()
                .at
                ?.resource shouldBe shared.toSkir()
            inspect(working).type shouldBe row.type
        }
    }
}
