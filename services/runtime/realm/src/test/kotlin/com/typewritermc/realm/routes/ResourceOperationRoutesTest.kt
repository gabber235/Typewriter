@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.routes

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.HierarchyPath
import com.typewritermc.authoring.PlacementAnchor
import com.typewritermc.authoring.RealmRootDefinition
import com.typewritermc.authoring.TimelineEntryPlacement
import com.typewritermc.authoring.field
import com.typewritermc.authoring.fieldMap
import com.typewritermc.authoring.of
import com.typewritermc.authoring.requireValid
import com.typewritermc.authoring.root
import com.typewritermc.elements.Area
import com.typewritermc.elements.area
import com.typewritermc.engine.pages.StaticPage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.expression.literal
import com.typewritermc.library.LibraryDefinition
import com.typewritermc.library.Page
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.tag
import com.typewritermc.library.taxonomy
import com.typewritermc.library.title
import com.typewritermc.operations.Delete
import com.typewritermc.operations.Duplicate
import com.typewritermc.operations.LinkWith
import com.typewritermc.operations.LinkWithDuplicate
import com.typewritermc.operations.LinkWithInput
import com.typewritermc.operations.LinkWithInputDefinition
import com.typewritermc.operations.MoveToOwner
import com.typewritermc.operations.MoveToOwnerInput
import com.typewritermc.operations.MoveToOwnerInputDefinition
import com.typewritermc.operations.Unlink
import com.typewritermc.operations.UnlinkInput
import com.typewritermc.operations.UnlinkInputDefinition
import com.typewritermc.operations.capability
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.link
import com.typewritermc.realm.testing.links
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.value
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureStaticEntry
import com.typewritermc.testing.routes.chapter
import com.typewritermc.testing.routes.fixtureGraphEntry
import com.typewritermc.testing.routes.fixtureGraphPage
import com.typewritermc.testing.routes.fixtureStaticEntry
import com.typewritermc.testing.routes.fixtureTimelineEntry
import com.typewritermc.testing.routes.fixtureTimelinePage
import com.typewritermc.testing.routes.name
import com.typewritermc.types.fieldMap
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.consequence.Consequence
import skirout.editor.v1.consequence.Recovery
import skirout.editor.v1.resource_operations.AuthoringActionResult
import skirout.editor.v1.resource_operations.OperationSelectionEffect
import skirout.editor.v1.resource_operations.ResolveDropCandidatesResult
import skirout.editor.v1.resource_operations.ResolveResourceOperationsResult
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

private class LaidOut(
    val other: SetupHandle<StaticPage>,
    val area: SetupHandle<Area>,
    val inner: SetupHandle<Area>,
    val onArea: SetupHandle<FixtureStaticEntry>,
    val onInner: SetupHandle<FixtureStaticEntry>,
)

val ResourceOperationRoutesTest by testSuite {
    val tagGraph =
        setup("tag-graph") {
            val (parent, tag, loose) =
                taxonomy {
                    val parent = tags.tag("parent") { name("Adventure") }
                    Triple(
                        parent,
                        tags.tag("tag") {
                            name("Quest")
                            parents = setOf(parent)
                        },
                        tags.tag("loose") { name("Loose") },
                    )
                }
            val book =
                library {
                    books.book("book") {
                        title("Tutorial")
                        handle
                    }
                }
            TagGraph(book, tag, parent, loose)
        }

    val shelves =
        setup("shelves") {
            library {
                val moved =
                    books.book("source") {
                        title("Source")
                        listOf(
                            pages.fixtureTimelinePage("first") {
                                chapter(HierarchyPath.parse("intro"))
                                handle
                            },
                            pages.fixtureTimelinePage("second") {
                                chapter(HierarchyPath.parse("intro"))
                                handle
                            },
                            pages.fixtureTimelinePage("other") {
                                chapter(HierarchyPath.parse("outro"))
                                handle
                            },
                        )
                    }
                val (destination, residents) =
                    books.book("destination") {
                        title("Destination")
                        handle to
                            listOf(
                                pages.fixtureTimelinePage("resident") {
                                    chapter(HierarchyPath.parse("intro"))
                                    handle
                                },
                                pages.fixtureTimelinePage("peer") {
                                    chapter(HierarchyPath.parse("outro"))
                                    handle
                                },
                            )
                    }
                Shelves(destination, moved, residents)
            }
        }

    val canvas =
        setup("canvas") {
            library {
                books.book("elements") {
                    title("Library")
                    val (graph, graphEntry) =
                        pages.fixtureGraphPage("graph") {
                            name("Page 0")
                            handle to elements.fixtureGraphEntry("graph-entry") { placement = GraphPlacement(0, 0, 2, 2) }
                        }
                    val (canvas, residentEntry) =
                        pages.fixtureGraphPage("canvas") {
                            name("Page 1")
                            handle to elements.fixtureGraphEntry("resident-entry") { placement = GraphPlacement(0, 0, 2, 2) }
                        }
                    val (timeline, timelineEntry) =
                        pages.fixtureTimelinePage("timeline") {
                            name("Page 2")
                            handle to elements.fixtureTimelineEntry("timeline-entry") { placement = TimelineEntryPlacement(0) }
                        }
                    Canvas(handle, graph, canvas, timeline, graphEntry, residentEntry, timelineEntry)
                }
            }
        }

    val laidOut =
        setup("laid-out") {
            library {
                books.book("elements") {
                    title("Library")
                    val other = pages.staticPage("other") { handle }
                    pages.staticPage("market") {
                        val area = elements.area("area") { placement = GraphPlacement(0, 0, 20, 10) }
                        val inner = elements.area("inner") { placement = GraphPlacement(10, 1, 8, 6) }
                        val onArea = elements.fixtureStaticEntry("on-area") { placement = GraphPlacement(1, 1, 4, 1) }
                        val onInner = elements.fixtureStaticEntry("on-inner") { placement = GraphPlacement(11, 2, 4, 1) }
                        // Only its left side is over the area, so its middle is not.
                        elements.fixtureStaticEntry("beside") { placement = GraphPlacement(19, 3, 4, 1) }
                        LaidOut(other, area, inner, onArea, onInner)
                    }
                }
            }
        }

    test("every resource gets the core operations its graph facts allow") {
        withSetup(tagGraph) { graph ->
            operationsOf(graph.book.resource) shouldBe setOf("MoveToOwner", "LinkWith", "Duplicate", "Delete")
            operationsOf(graph.tag.resource) shouldBe setOf("MoveToOwner", "LinkWith", "Unlink", "Duplicate", "LinkWithDuplicate", "Delete")
            operationsOf(graph.book.resource, graph.tag.resource) shouldBe setOf("MoveToOwner", "LinkWith", "Unlink", "Duplicate", "Delete")
            operationsOf(singleOf(LibraryDefinition.id)) shouldBe emptySet()
            operationsOf(singleOf(RealmRootDefinition.id)) shouldBe emptySet()
        }
    }

    test("operations resolve in group order and carry their capability and drop") {
        withSetup(tagGraph) { graph ->
            val resolved = (operations.resolve(graph.tag.resource) as ResolveResourceOperationsResult.ResolvedWrapper).value.operations
            resolved.map { it.definition.id.simpleName } shouldBe
                listOf("MoveToOwner", "LinkWith", "Unlink", "Duplicate", "LinkWithDuplicate", "Delete")
            val move = resolved.first().definition
            move.capability.value shouldBe operations.operation(MoveToOwner).capability.value
            val dropHints =
                resolved.mapNotNull { operation ->
                    operation.definition.drop?.let { drop -> operation.definition.id.simpleName to drop.hint }
                }
            dropHints.toMap() shouldBe mapOf("MoveToOwner" to "Move here", "LinkWith" to "Link", "Unlink" to "Unlink")
            resolved
                .last()
                .definition.presentation.shortcut shouldBe skirout.editor.v1.operation.OperationShortcut.DELETE
        }
    }

    test("a linked duplicate of a tag is saved under the same parents, linked to the original, and selected") {
        withSetup(tagGraph) { graph ->
            val before = resources
            val preview =
                operations.routes
                    .prepare(operations.prepare(operations.operation(LinkWithDuplicate), graph.tag.resource))
                    .shouldBeInstanceOf<AuthoringActionResult.PreviewWrapper>()
            resources shouldBe before

            commit(preview.value.edit.requireValid()).shouldBeCommitted()

            val saved = resources
            val copy = (saved.keys - before.keys).single()
            (preview.value.selection as OperationSelectionEffect.ReplaceWrapper).value.map { it.value } shouldBe listOf(copy.value)
            saved.getValue(graph.tag.resource).links("parents").toSet() shouldBe setOf(graph.parent.resource, copy)
            saved.getValue(copy).links("parents") shouldBe listOf(graph.parent.resource)
        }
    }

    test("moving pages to another book keeps their chapters") {
        withSetup(shelves, catalog = routeFixtureCatalog) { (destination, moved, residents) ->
            val before = resources

            val saved =
                operations.commit(
                    operations.prepare(
                        operations.operation(MoveToOwner),
                        moved[1].resource,
                        moved[0].resource,
                        moved[2].resource,
                        input = operations.input(MoveToOwnerInput(destination.id), MoveToOwnerInputDefinition.id),
                    ),
                )

            moved.forEach { page ->
                val id = page.resource
                saved.getValue(id).link("book") shouldBe destination.resource
                saved.getValue(id).value("chapter") shouldBe before.getValue(id).value("chapter")
            }
            saved.getValue(destination.resource).links("pages") shouldContainAll (residents + moved).map { it.resource }
        }
    }

    test("moving an entry into a page that is not a graph layout keeps its placement") {
        withSetup(canvas, catalog = routeFixtureCatalog) { page ->
            val before = resources

            val saved = move(page.graphEntry, page.timeline, PlacementAnchor(40.0, 40.0))

            val moved = saved.getValue(page.graphEntry.resource)
            moved.link("page") shouldBe page.timeline.resource
            moved.value("placement") shouldBe before.getValue(page.graphEntry.resource).value("placement")
        }
    }

    test("moving an entry into a graph layout places it clear of the members already there and keeps its size") {
        withSetup(canvas, catalog = routeFixtureCatalog) { page ->
            val saved = move(page.graphEntry, page.canvas)

            val moved = saved.getValue(page.graphEntry.resource)
            moved.link("page") shouldBe page.canvas.resource
            val placement = moved.graphPlacement()
            placement.intersectsWithGap(saved.getValue(page.residentEntry.resource).graphPlacement()) shouldBe false
            (placement.width to placement.height) shouldBe (2 to 2)
        }
    }

    test("moving an entry onto a graph canvas places it at the anchor") {
        withSetup(canvas, catalog = routeFixtureCatalog) { page ->
            val saved = move(page.graphEntry, page.canvas, PlacementAnchor(20.0, 20.0))

            saved.getValue(page.graphEntry.resource).graphPlacement() shouldBe GraphPlacement(19, 19, 2, 2)
        }
    }

    test("moving an area to another page takes what lies on it along, in the same places on it") {
        withSetup(laidOut, catalog = routeFixtureCatalog) { page ->
            val before = resources

            val saved =
                operations.commit(
                    operations.prepare(
                        operations.operation(MoveToOwner),
                        page.area.resource,
                        input = operations.input(MoveToOwnerInput(page.other.id), MoveToOwnerInputDefinition.id),
                    ),
                )

            val moved = saved.filterValues { it.fieldMap["page"] != null && it.link("page") == page.other.resource }.keys
            moved shouldBe setOf(page.area, page.inner, page.onArea, page.onInner).mapTo(hashSetOf()) { it.resource }
            moved
                .map { id ->
                    val (was, now) = before.getValue(id).graphPlacement() to saved.getValue(id).graphPlacement()
                    now.x - was.x to now.y - was.y
                }.distinct()
                .size shouldBe 1
        }
    }

    test("duplicating an area copies what lies on it") {
        withSetup(laidOut, catalog = routeFixtureCatalog) { page ->
            val before = resources

            val saved = operations.commit(operations.prepare(operations.operation(Duplicate), page.inner.resource))

            (saved - before.keys).values.map { it.configuration } shouldContainExactlyInAnyOrder
                listOf(page.inner, page.onInner).map { before.getValue(it.resource).configuration }
        }
    }

    test("deleting an area leaves what lies on it") {
        withSetup(laidOut, catalog = routeFixtureCatalog) { page ->
            val before = resources

            val saved = operations.commit(operations.prepare(operations.operation(Delete), page.area.resource))

            before.keys - saved.keys shouldBe setOf(page.area.resource)
        }
    }

    test("Delete tells that what lies on an area stays, unless it is deleted too") {
        withSetup(laidOut, catalog = routeFixtureCatalog) { page ->
            fun told(vararg targets: ResourceId) =
                (operations.resolve(*targets) as ResolveResourceOperationsResult.ResolvedWrapper)
                    .value.operations
                    .single { it.definition.id.simpleName == "Delete" }
                    .consequence
                    ?.outcome

            told(page.inner.resource) shouldBe literal("What lies on it stays on the page.").toNode()
            told(page.inner.resource, page.onInner.resource) shouldBe null
        }
    }

    test("a card without a size does not take the operations of an area away") {
        withSetup(laidOut, catalog = routeFixtureCatalog) { page ->
            val offered = operationsOf(page.area.resource)
            val width = ValueLocation.of(page.onArea.resource, ValuePath.root.field("placement").field("width"))
            commit(EditIntent.createSetValue(at = width, value = DataValue.IntegerWrapper("0"))).shouldBeCommitted()

            operationsOf(page.area.resource) shouldBe offered
            val saved = operations.commit(operations.prepare(operations.operation(Delete), page.area.resource))
            (page.area.resource in saved) shouldBe false
        }
    }

    test("a preparation the planner rejects is invalid with the broken rule") {
        withSetup(tagGraph, catalog = RealmCatalog(operations = { origin -> listOf(recreateTag(origin)) })) { graph ->
            val result = operations.routes.prepare(operations.prepare(operations.operation("fixture.RecreateTag"), graph.tag.resource))

            result
                .shouldBeInstanceOf<AuthoringActionResult.InvalidErrorWrapper>()
                .value.diagnostics
                .map { it.code } shouldContain
                "resource_already_exists"
        }
    }

    test("duplicating an entry inside a page that is not a graph layout needs no placement") {
        withSetup(canvas, catalog = routeFixtureCatalog) { page ->
            val before = resources

            val saved = operations.commit(operations.prepare(operations.operation(Duplicate), page.timelineEntry.resource))

            val copy = saved.getValue((saved.keys - before.keys).single())
            copy.link("page") shouldBe page.timeline.resource
            copy.value("placement") shouldBe before.getValue(page.timelineEntry.resource).value("placement")
        }
    }

    test("deleting a selection removes it with everything it owns") {
        withSetup(canvas, catalog = routeFixtureCatalog) { page ->
            val saved = operations.commit(operations.prepare(operations.operation(Delete), page.graph.resource))

            (page.graph.resource in saved) shouldBe false
            (page.graphEntry.resource in saved) shouldBe false
            (page.canvas.resource in saved) shouldBe true
        }
    }

    test("Delete tells the same consequence before and after preparing: how much goes along, and that undo brings it back") {
        withSetup(canvas, catalog = routeFixtureCatalog) { page ->
            fun told(vararg targets: ResourceId) =
                (operations.resolve(*targets) as ResolveResourceOperationsResult.ResolvedWrapper)
                    .value.operations
                    .single { it.definition.id.simpleName == "Delete" }
                    .consequence

            told(page.graphEntry.resource) shouldBe Consequence(outcome = null, recovery = Recovery.UNDO, readFirst = null)
            val withEntry = told(page.graph.resource)
            withEntry?.outcome shouldBe literal("The one thing inside goes too.").toNode()
            // What is deleted itself is not counted again.
            told(page.graph.resource, page.graphEntry.resource)?.outcome shouldBe null

            operations.routes
                .prepare(operations.prepare(operations.operation(Delete), page.graph.resource))
                .shouldBeInstanceOf<AuthoringActionResult.PreviewWrapper>()
                .value.consequence shouldBe withEntry
        }
    }

    test("a tag dropped onto a book is linked through the book's tags") {
        withSetup(tagGraph) { graph ->
            val before = resources

            val saved = link(LinkWith, graph.tag, LinkWithInput(graph.book.id))

            saved.getValue(graph.book.resource).links("tags") shouldBe listOf(graph.tag.resource)
            saved.getValue(graph.tag.resource).fields shouldBe before.getValue(graph.tag.resource).fields
        }
    }

    test("a tag dropped onto a tag becomes its child") {
        withSetup(tagGraph) { graph ->
            val saved = link(LinkWith, graph.loose, LinkWithInput(graph.tag.id))

            saved.getValue(graph.loose.resource).links("parents") shouldBe listOf(graph.tag.resource)
            saved.getValue(graph.tag.resource).links("parents") shouldBe listOf(graph.parent.resource)
        }
    }

    test("linking a tag to the parent it already has changes nothing") {
        withSetup(tagGraph) { graph ->
            val before = resources

            link(LinkWith, graph.tag, LinkWithInput(graph.parent.id)) shouldBe before
        }
    }

    test("unlinking a tag from its parent removes the link") {
        withSetup(tagGraph) { graph ->
            val saved = link(Unlink, graph.tag, UnlinkInput(graph.parent.id))

            saved.getValue(graph.tag.resource).links("parents") shouldBe emptyList()
        }
    }

    test("drop candidates come from the declared candidates of enabled operations") {
        withSetup(tagGraph + canvas, catalog = routeFixtureCatalog) { (graph, page) ->
            val entry = drops(page.graphEntry.resource)
            entry.keys shouldBe setOf("MoveToOwner")
            entry.getValue("MoveToOwner").destinations.toSet() shouldBe setOf(page.canvas.resource, page.timeline.resource)
            entry.getValue("MoveToOwner").complete shouldBe true

            val tag = drops(graph.tag.resource)
            tag.getValue("LinkWith").destinations.toSet() shouldBe setOf(graph.book.resource, page.book.resource, graph.loose.resource)
            tag.getValue("Unlink").destinations shouldBe listOf(graph.parent.resource)
            drops(singleOf(LibraryDefinition.id)) shouldBe emptyMap()
        }
    }

    test("drop candidates are capped and marked incomplete") {
        withSetup(tagGraph, catalog = RealmCatalog(operations = { origin -> listOf(manyCandidates(origin)) })) { graph ->
            val many = drops(graph.tag.resource).getValue("ManyCandidates")

            many.destinations.size shouldBe 200
            many.complete shouldBe false
        }
    }

    test("a failing availability callback fails menu resolution but not drops or the preparation of another operation") {
        withSetup(tagGraph, catalog = RealmCatalog(operations = { origin -> listOf(brokenAvailability(origin)) })) { graph ->
            operations
                .resolve(graph.tag.resource)
                .shouldBeInstanceOf<ResolveResourceOperationsResult.FailedErrorWrapper>()
                .value.diagnostics
                .map { it.code } shouldBe listOf("resolution_failed")
            // Drops only evaluate operations that declare a drop field.
            operations.dropCandidates(graph.tag.resource).shouldBeInstanceOf<ResolveDropCandidatesResult.ResolvedWrapper>()
            operations.routes
                .prepare(operations.prepare(operations.operation(Delete), graph.tag.resource))
                .shouldBeInstanceOf<AuthoringActionResult.PreviewWrapper>()
            operations.routes
                .prepare(operations.prepare(operations.operation("fixture.BrokenAvailability"), graph.tag.resource))
                .shouldBeInstanceOf<AuthoringActionResult.FailedErrorWrapper>()
                .value.diagnostics
                .map { it.code } shouldBe listOf("resolution_failed")
        }
    }

    test("an operation whose callbacks deny permission is refused as permission_denied when resolving, dropping or preparing it") {
        withSetup(tagGraph, catalog = RealmCatalog(operations = { origin -> listOf(guarded(origin)) })) { graph ->
            val denied = listOf("permission_denied" to LOCKED)

            operations
                .resolve(graph.tag.resource)
                .shouldBeInstanceOf<ResolveResourceOperationsResult.PermissionDeniedErrorWrapper>()
                .value.diagnostics
                .map { it.code to it.message } shouldBe denied
            operations
                .dropCandidates(graph.tag.resource)
                .shouldBeInstanceOf<ResolveDropCandidatesResult.PermissionDeniedErrorWrapper>()
                .value.diagnostics
                .map { it.code to it.message } shouldBe denied
            operations.routes
                .prepare(operations.prepare(operations.operation("fixture.Guarded"), graph.tag.resource))
                .shouldBeInstanceOf<AuthoringActionResult.PermissionDeniedErrorWrapper>()
                .value.diagnostics
                .map { it.code to it.message } shouldBe denied
        }
    }

    test("a resolution against an older saved observation answers with the current one") {
        withSetup(tagGraph) { graph ->
            val request = operations.resolveRequest(graph.book.resource)
            val current = request.context.confirmedObservation

            val response =
                operations.routes.resolve(
                    request.copy(context = request.context.copy(confirmedObservation = AuthoringObservationId(value = "previous"))),
                )

            response.shouldBeInstanceOf<ResolveResourceOperationsResult.StaleObservationErrorWrapper>().value.actual shouldBe current
        }
    }

    test("a resolution against an older catalog answers with the current generation") {
        withSetup(tagGraph) { graph ->
            val request = operations.resolveRequest(graph.book.resource)

            val response =
                operations.routes.resolve(
                    request.copy(invocation = request.invocation.copy(catalog = CatalogGeneration(value = "previous"))),
                )

            response.shouldBeInstanceOf<ResolveResourceOperationsResult.CatalogChangedErrorWrapper>().value.actualGeneration shouldBe
                request.invocation.catalog
        }
    }

    test("a resolution without targets is invalid") {
        withSetup(tagGraph) { graph ->
            val request = operations.resolveRequest(graph.book.resource)

            val response = operations.routes.resolve(request.copy(invocation = request.invocation.copy(targets = emptyList())))

            response
                .shouldBeInstanceOf<ResolveResourceOperationsResult.InvalidErrorWrapper>()
                .value.diagnostics
                .map { it.code } shouldBe
                listOf("invalid_operation_context")
        }
    }
}
