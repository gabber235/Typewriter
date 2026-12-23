@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.routes

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.ResourceDraft
import com.typewritermc.discovery.ProviderOrigin
import com.typewritermc.library.TagDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.tag
import com.typewritermc.library.taxonomy
import com.typewritermc.operations.AnyResourceSubjects
import com.typewritermc.operations.LinkWithInput
import com.typewritermc.operations.LinkWithInputDefinition
import com.typewritermc.operations.LinkWithInputFields
import com.typewritermc.operations.MoveToOwner
import com.typewritermc.operations.OperationInput
import com.typewritermc.operations.ResourceOperationSpecImpl
import com.typewritermc.operations.collectOperation
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.fixtureGraphEntry
import com.typewritermc.testing.routes.fixtureGraphPage
import com.typewritermc.testing.routes.fixtureTimelinePage
import com.typewritermc.testing.routes.name
import com.typewritermc.types.ResourceId
import com.typewritermc.types.namedUse
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.test.runTest
import skirout.editor.v1.collection.CollectionReadSource
import skirout.editor.v1.collection.OperationCandidateCollection
import skirout.editor.v1.collection.ReadCollectionResponse
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CapabilityId
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ResourceMatch

val OperationCandidateReadRoutesTest by testSuite {
    fun tags(vararg names: String) =
        setup("tags") {
            taxonomy {
                names.mapIndexed { index, name ->
                    tags.tag("tag-$index") {
                        name(name)
                        handle
                    }
                }
            }
        }

    /** An entry on "Page 0", and the two other pages it can move to. */
    val pages =
        setup("candidate-pages") {
            library {
                books.book("pages") {
                    val entry =
                        pages.fixtureGraphPage("graph") {
                            name("Page 0")
                            elements.fixtureGraphEntry("entry") { placement = GraphPlacement() }
                        }
                    val second =
                        pages.fixtureTimelinePage("second") {
                            name("Harbor")
                            handle
                        }
                    val first =
                        pages.fixtureGraphPage("first") {
                            name("Castle")
                            handle
                        }
                    Triple(entry, first, second)
                }
            }
        }

    test("the best match is offered first and every match is counted, however many candidates are declared before it") {
        runTest {
            lateinit var offered: List<ResourceId>
            val names = (0 until 120).map { "Quest log %03d".format(it) } + "Quest"
            withSetup(tags(*names.toTypedArray()), catalog = offeringCatalog { offered.asSequence() }) { handles ->
                offered = handles.map { it.id }
                collectionReads { wire ->
                    val offering = operations.operation("fixture.Offering")
                    val source = operations.candidates(offering, "target", handles.first().resource)

                    wire
                        .read(readRequest(search = "quest", source = source, limit = 1))
                        .found shouldBe (listOf(offered.last().value) to 121)
                }
            }
        }
    }

    test("without a search the candidates follow their name, and ranges continue one another") {
        runTest {
            lateinit var offered: List<ResourceId>
            val named = tags("Cherry", "apple", "Banana", "Never offered")
            withSetup(named, catalog = offeringCatalog { offered.asSequence() }) { handles ->
                val (cherry, apple, banana) = handles.map { it.id }
                offered = listOf(cherry, apple, ResourceId("gone"), apple, banana)
                collectionReads { wire ->
                    val offering = operations.operation("fixture.Offering")
                    val source = operations.candidates(offering, "target", handles.first().resource)

                    wire.read(readRequest(source = source, limit = 2)).found shouldBe (listOf(apple.value, banana.value) to 3)
                    wire.read(readRequest(source = source, from = 2, limit = 2)).found shouldBe (listOf(cherry.value) to 3)
                }
            }
        }
    }

    test("only what the operation accepts is found, with the caller's unsaved edits applied") {
        runTest {
            withSetup(pages, catalog = routeFixtureCatalog) { (entry, first, second) ->
                collectionReads { wire ->
                    val source = operations.candidates(operations.operation(MoveToOwner), "destination", entry.resource)
                    val renamed = mapOf(first.resource to resources.getValue(first.resource).named("Zoo"))

                    wire.read(readRequest(source = source)).found shouldBe (listOf(first.id.value, second.id.value) to 2)
                    wire.read(readRequest(search = "harbor", source = source)).found shouldBe (listOf(second.id.value) to 1)
                    wire.read(readRequest(search = "nothing", source = source)).found shouldBe (emptyList<String>() to 0)
                    wire.read(readRequest(source = source, edited = renamed)).found shouldBe (listOf(second.id.value, first.id.value) to 2)
                    wire.read(readRequest(search = "zoo", source = source, edited = renamed)).found shouldBe (listOf(first.id.value) to 1)
                    wire.read(readRequest(source = source, removed = setOf(first.resource))).found shouldBe (listOf(second.id.value) to 1)
                }
            }
        }
    }

    test("candidates of an operation that denies permission are refused as denied, with its reason") {
        runTest {
            withSetup(tags("Tag"), catalog = RealmCatalog(operations = { listOf(guarded(it)) })) { (tag) ->
                collectionReads { wire ->
                    val source = operations.candidates(operations.operation("fixture.Guarded"), "target", tag.resource)

                    wire
                        .read(readRequest(source = source))
                        .shouldBeInstanceOf<ReadCollectionResponse.PermissionDeniedErrorWrapper>()
                        .value.diagnostics
                        .single()
                        .message shouldBe LOCKED
                }
            }
        }
    }

    test("candidates nobody may ask for are refused with the reason") {
        runTest {
            val shelf = setup("shelf") { library { books.book("book") { handle } } }
            val catalog = RealmCatalog(operations = { listOf(offering(it) { error("The tags could not be read.") }) })
            withSetup(tags("Tag") + shelf, catalog = catalog) { (tags, book) ->
                val tag = tags.single().resource
                collectionReads { wire ->
                    val offering = operations.operation("fixture.Offering")
                    val offered = operations.candidates(offering, "target", tag)
                    val previous = CatalogGeneration(value = "previous")
                    val refused =
                        mapOf(
                            offered to "The tags could not be read.",
                            operations.candidates(offering, "target", book.resource) to "does not apply",
                            operations.candidates(offering, "target", ResourceId("gone").toSkir()) to "unavailable",
                            offered.changed { it.copy(capability = CapabilityId(value = "unknown")) } to "no operation search unknown",
                            offered.changed { it.copy(invocation = it.invocation.copy(catalog = previous)) } to "another catalog",
                        )
                    refused.forEach { (source, reason) ->
                        withClue(reason) {
                            wire
                                .read(readRequest(source = source))
                                .shouldBeInstanceOf<ReadCollectionResponse.InvalidErrorWrapper>()
                                .value.diagnostics
                                .single()
                                .message shouldContain reason
                        }
                    }
                }
            }
        }
    }
}

private fun offeringCatalog(candidates: () -> Sequence<ResourceId>) = RealmCatalog(operations = { listOf(offering(it, candidates)) })

/** A Tag operation whose input field offers [candidates]. */
private fun offering(
    origin: ProviderOrigin,
    candidates: () -> Sequence<ResourceId>,
) = collectOperation<ResourceDraft, LinkWithInput>(
    origin,
    "fixture.Offering",
    ResourceMatch.TypeWrapper(TagDefinition.id.namedUse()),
    AnyResourceSubjects,
    OperationInput.Typed(LinkWithInputDefinition.use),
    "Offering",
) { spec ->
    with(ResourceOperationSpecImpl(spec)) {
        input { LinkWithInputFields.target { candidates { candidates() } } }
        prepare { error("Reading candidates never prepares the operation.") }
    }
}

private fun CollectionReadSource.changed(change: (OperationCandidateCollection) -> OperationCandidateCollection) =
    CollectionReadSource.OperationCandidatesWrapper(change((this as CollectionReadSource.OperationCandidatesWrapper).value))

private fun AuthoringRecord.named(name: String): AuthoringRecord =
    copy(fields = fields.map { if (it.name == "name") it.copy(value = DataValue.StringValueWrapper(name)) else it })
