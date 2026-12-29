package com.typewritermc.realm.operation

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.fieldMap
import com.typewritermc.authoring.of
import com.typewritermc.authoring.text
import com.typewritermc.authoring.with
import com.typewritermc.engine.events.VariableEventEntry
import com.typewritermc.engine.events.VariableEventEntryDefinition
import com.typewritermc.engine.pages.SequenceEntryDefinition
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.engine.pages.SequencePageDefinition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.events.StoredVariable
import com.typewritermc.events.VariableLinks
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.library.PageElements
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.elementWrites
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.Ref
import com.typewritermc.types.fieldMap
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.test.runTest
import skirout.editor.v1.catalog.PreparationOperation
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PrepareValueResult
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.atomic.AtomicInteger

val PreparationCoordinatorTestSuite by testSuite {
    test("concurrent identical preparations each get their own evaluated result") {
        runTest {
            RealmFixture.core().use { realm ->
                val evaluations = AtomicInteger()
                val release = CompletableDeferred<Unit>()
                val coordinator =
                    realm.preparations { _, _ ->
                        val value = evaluations.incrementAndGet()
                        release.await()
                        PrepareValueResult.ReadyWrapper(prepared(value.toString()))
                    }
                val request = request(realm.generation)
                val callers = List(12) { async { coordinator.prepare(request) } }
                release.complete(Unit)
                val results = callers.awaitAll()
                results.toSet().size shouldBe 12
            }
        }
    }
    test("a new Variable Event asks only for its links, and what it starts with fits once its variable is chosen") {
        lateinit var variable: Ref<VariableLinks.Subscriber, StoredVariable>
        lateinit var page: Ref<PageElements.Element, SequencePage>
        val content =
            setup("new-variable-event") {
                library {
                    books.book("hunt") {
                        pages.staticPage("score") {
                            variable =
                                Ref(
                                    elements
                                        .variable<Protagonist, Int>("kills", ProtagonistDefinition.id.use(), intUse) {
                                            keys(perPlayer)
                                            name("kills")
                                            holds(oneValue(intUse, Var.Value(0)))
                                        }.id,
                                )
                        }
                        page = Ref(pages.sequencePage("events") { handle }.id)
                    }
                }
            }
        withSetup(content, catalog = routeFixtureCatalog) {
            val event = ResourceId(value = "new-event")
            val target = PreparationTarget.createResource(id = event, configuration = TypeSelection.of(VariableEventEntryDefinition.id))
            val step =
                preparations(INITIALIZING)
                    .step(
                        PreparationOperation.StartWrapper(
                            ValuePreparationRequest(catalog = generation, target = target, suppliedValue = null),
                        ),
                    )

            val draft = step.shouldBeInstanceOf<PrepareValueResult.NeedsInputWrapper>().value
            draft.requiredInputs.map { it.path.text }.toSet() shouldBe setOf("page", "variable")

            val linked =
                encoder.record(
                    TypeSelection.of(VariableEventEntryDefinition.id),
                    VariableEventEntry<Protagonist, Int>(page, "praise", GraphPlacement(), variable),
                )
            val started =
                listOf("name", "variable").fold((draft.content as PreparedContent.RecordWrapper).value) { record, field ->
                    record.with(field, linked.fieldMap.getValue(field))
                }
            val (_, writes) = elementWrites(event, SequencePageDefinition.id, SequenceEntryDefinition.id) { started }
            commit { writes() }.shouldBeCommitted()
            settle()
            errorsOn(event).map { it.code to it.message } shouldBe emptyList()
        }
    }
    test("changed supplied values are independently evaluated") {
        runTest {
            RealmFixture.core().use { realm ->
                val coordinator =
                    realm.preparations { request, _ ->
                        val supplied =
                            ((request as PreparationOperation.StartWrapper).value.suppliedValue as DataValue.RecordWrapper)
                                .value.fieldMap
                        val seed = supplied.getValue("seed") as DataValue.StringValueWrapper
                        PrepareValueResult.ReadyWrapper(prepared(seed.value))
                    }
                coordinator.prepare(request(realm.generation, "first")) shouldBe prepared("first")
                coordinator.prepare(request(realm.generation, "second")) shouldBe prepared("second")
            }
        }
    }
    test("an old request is rejected after catalog replacement") {
        runTest {
            RealmFixture.core().use { realm ->
                val coordinator = realm.preparations { _, _ -> PrepareValueResult.ReadyWrapper(prepared("captured")) }
                val request = request(realm.generation)
                coordinator.prepare(request) shouldBe prepared("captured")
                realm.restart()
                shouldThrow<PreparationCatalogChanged> { coordinator.prepare(request) }.actual shouldBe realm.generation
            }
        }
    }
}
