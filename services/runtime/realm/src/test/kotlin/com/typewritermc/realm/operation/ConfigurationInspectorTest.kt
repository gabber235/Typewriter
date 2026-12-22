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
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.LibraryDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.realm.routes.operations
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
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
import skirout.editor.v1.presentation.PresentationPartId
import skirout.editor.v1.resource_operations.AuthoringAction
import skirout.editor.v1.resource_operations.ConfigurationChange
import skirout.editor.v1.resource_operations.InspectResourceRequest
import skirout.editor.v1.resource_operations.InspectResourceResult
import skirout.editor.v1.resource_operations.InspectorWriter
import skirout.editor.v1.type_catalog.DataValue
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
