package com.typewritermc.realm.routes

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.ValueReplacement
import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.field
import com.typewritermc.authoring.fieldMap
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.authoring.root
import com.typewritermc.authoring.with
import com.typewritermc.authoring.writeField
import com.typewritermc.engine.events.deadlineEventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.overrides.during
import com.typewritermc.engine.overrides.name
import com.typewritermc.engine.overrides.overrideEntry
import com.typewritermc.engine.overrides.result
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.library.BookImport
import com.typewritermc.library.FilledPerUse
import com.typewritermc.library.Imports
import com.typewritermc.library.Reusable
import com.typewritermc.library.book
import com.typewritermc.library.imports
import com.typewritermc.library.library
import com.typewritermc.library.reuse
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.contentTypes
import com.typewritermc.realm.formula.chainCatalog
import com.typewritermc.realm.formula.use
import com.typewritermc.realm.operation.WorkingObservation
import com.typewritermc.realm.operation.operationObservation
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.board
import com.typewritermc.realm.testing.column
import com.typewritermc.realm.testing.commitAlias
import com.typewritermc.realm.testing.commitBoard
import com.typewritermc.realm.testing.commitBound
import com.typewritermc.realm.testing.commitDefinition
import com.typewritermc.realm.testing.commitEchoes
import com.typewritermc.realm.testing.delete
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.plainType
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.rowsOf
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.staticPage
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FAILING_COLUMN
import com.typewritermc.testing.routes.FixtureBoardDefinition
import com.typewritermc.testing.routes.FixtureColumn
import com.typewritermc.testing.routes.FixtureContested
import com.typewritermc.testing.routes.FixtureContestedDefinition
import com.typewritermc.testing.routes.FixtureMirror
import com.typewritermc.testing.routes.FixtureMirrorDefinition
import com.typewritermc.testkit.setup.filled
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.testkit.setup.useOf
import com.typewritermc.types.Ref
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.integer
import com.typewritermc.types.toSkir
import com.typewritermc.types.toUse
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.content_types.ContentTypeMeaning
import skirout.editor.v1.content_types.ResolveContentTypesRequest
import skirout.editor.v1.content_types.ResolveContentTypesResponse
import skirout.editor.v1.content_types.UnavailableContentType
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** What an editor learns about the types that the content of a resource decides. */
val ContentTypeRoutesTest by testSuite {
    test("a type a resource computes is answered with its fields, and follows columns that are not applied yet") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val board = commitBoard("scores", column("gold", number = true)).created()

            meanings(board).fieldsOf(rowsOf(board)) shouldBe listOf("gold" to intUse)

            val edited = mapOf(board to withColumns(board, column("gold"), column("note")))
            meanings(board, edited = edited).fieldsOf(rowsOf(board)) shouldBe listOf("gold" to textUse, "note" to textUse)
        }
    }

    test("a type that follows a linked resource is answered as that one's, with what that one means beside it") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val first = commitBoard("first", column("gold", number = true)).created()
            val second = commitBoard("second", column("note")).created()
            val alias = commitAlias("alias", first).created()

            val saved = meanings(alias)
            saved.getValue(rowsOf(alias).id) shouldBe ContentTypeMeaning.SameAsWrapper(rowsOf(first))
            saved.fieldsOf(rowsOf(first)) shouldBe listOf("gold" to intUse)

            val relinked = meanings(alias, edited = mapOf(alias to linkedAs(commitAlias("other", second).created(), alias)))
            relinked.getValue(rowsOf(alias).id) shouldBe ContentTypeMeaning.SameAsWrapper(rowsOf(second))
            relinked.fieldsOf(rowsOf(second)) shouldBe listOf("note" to textUse)
        }
    }

    test("a type that follows a link nobody chose yet waits for that link, also while the unlinking is not applied") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val board = commitBoard("scores", column("gold")).created()
            val alias = commitAlias("alias", board).created()

            val unlinked = mapOf(alias to record(alias).with("board", DataValue.UNFILLED))

            meanings(alias, edited = unlinked) shouldBe mapOf(rowsOf(alias).id to waitsFor(alias, "board"))
        }
    }

    test("a type that is computed as having no fields waits for nothing") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val board = commitBoard("empty").created()

            meanings(board).fieldsOf(rowsOf(board)).shouldBeEmpty()
        }
    }

    test("a type that nothing decides says why, and which resource to fix") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val broken = commitBoard("broken", column(FAILING_COLUMN)).created()
            val mirror =
                commitBound(FixtureMirrorDefinition.id) { page -> FixtureMirror<Nothing>(page, GraphPlacement(), "mirror") }.created()
            val contested =
                commitBound(FixtureContestedDefinition.id) { page -> FixtureContested<Nothing>(page, GraphPlacement(), "both") }.created()
            val (echo, _) = commitEchoes()

            val answered = meanings(broken, mirror, contested, echo)

            answered.unavailable(rowsOf(broken)).let {
                it.code shouldBe "derived_type_failed"
                it.message shouldContain "The fixture bind fails on this column."
                it.at shouldBe broken
            }
            answered.unavailable(rowsOf(mirror)).code shouldBe "derived_type_loop"
            answered.unavailable(rowsOf(contested)).code shouldBe "derived_type_conflict"
            answered.unavailable(rowsOf(echo)).code shouldBe "content_alias_loop"
        }
    }

    test("a type that follows a resource whose own type fails names that resource as the one to fix") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val board = commitBoard("scores", column("gold")).created()
            val alias = commitAlias("alias", board).created()

            val edited = mapOf(board to withColumns(board, column(FAILING_COLUMN)))

            meanings(alias, edited = edited).unavailable(rowsOf(alias)).at shouldBe board
        }
    }

    test("one request answers several resources, each type once, and the types their values name") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val board = commitBoard("scores", column("gold")).created()
            val alias = commitAlias("alias", board).created()
            val holder = commitDefinition("best", plainType(rowsOf(board))).created()

            val answer = resolve(request(listOf(board, alias, holder))).shouldBeInstanceOf<ResolveContentTypesResponse.ResolvedWrapper>()

            answer.value.types.map { it.id } shouldContainExactlyInAnyOrder listOf(rowsOf(board).id, rowsOf(alias).id)
            meanings(holder).keys shouldContainAll listOf(rowsOf(board).id)
        }
    }

    test("what follows a variable has the type of its value, and waits for the choice that is still open") {
        val content =
            setup("followed") {
                library {
                    books.book("hunt") {
                        val kills =
                            pages.staticPage("score") {
                                elements.variable<Protagonist, Int>("kills", ProtagonistDefinition.id.use(), intUse) {
                                    keys(perPlayer)
                                    name("kills")
                                    holds(oneValue(intUse, Var.Value(0)))
                                }
                            }
                        val override =
                            pages.manifestPage("overrides") {
                                elements.overrideEntry<Int>("rage", intUse) {
                                    name("rage")
                                    variable = kills
                                    during(Var.Value(true))
                                    result(Var.Computed(Formula("value")))
                                }
                            }
                        pages.sequencePage("events") {
                            val change =
                                elements.variableEventEntry<Any, Int>("praise", ScalarKind.UNIT.use, intUse) {
                                    name("praise")
                                    variable = kills
                                }
                            val deadline =
                                elements.deadlineEventEntry<Any, Int>("due", ScalarKind.UNIT.use, intUse) {
                                    name("due")
                                    variable = kills
                                }
                            listOf(change.id, deadline.id, override.id).map { it.toSkir() } to kills.id.toSkir()
                        }
                    }
                }
            }
        withSetup(content, catalog = chainCatalog) { (followers, variable) ->
            val held = TypeDefinitionId.derived(variable, "T")
            val undecided = mapOf(variable to record(variable).with("holds", DataValue.UNFILLED))
            for (follower in followers) {
                withClue(record(follower).configuration.definition) {
                    val value = TypeDefinitionId.derived(follower, "T")
                    meanings(follower).getValue(value) shouldBe ContentTypeMeaning.SameAsWrapper(intUse)

                    val unlinked = mapOf(follower to record(follower).with("variable", DataValue.UNFILLED))
                    meanings(follower, edited = unlinked).getValue(value) shouldBe waitsFor(follower, "variable")
                }
            }

            // An event takes the type of its variable, which waits; an override reads what the variable holds itself.
            val (change, deadline, override) = followers
            val answered = meanings(change, deadline, override, edited = undecided)
            for (event in listOf(change, deadline)) {
                answered.getValue(TypeDefinitionId.derived(event, "T")) shouldBe ContentTypeMeaning.SameAsWrapper(held.use())
            }
            answered.getValue(held) shouldBe waitsFor(variable, "holds")
            answered.getValue(TypeDefinitionId.derived(override, "T")) shouldBe waitsFor(variable, "holds")
        }
    }

    test("a draft the realm would refuse to save still says what its types mean now") {
        val content =
            setup("refused") {
                library {
                    books.book("hunt") {
                        val (kills, title) =
                            pages.staticPage("score") {
                                val kills =
                                    elements.variable<Protagonist, Int>("kills", ProtagonistDefinition.id.use(), intUse) {
                                        keys(perPlayer)
                                        name("kills")
                                        holds(oneValue(intUse, Var.Value(0)))
                                    }
                                val title =
                                    elements.variable<Protagonist, String>("title", ProtagonistDefinition.id.use(), textUse) {
                                        keys(perPlayer)
                                        name("title")
                                        holds(oneValue(textUse, Var.Value("")))
                                    }
                                kills to title
                            }
                        pages.manifestPage("overrides") {
                            val rage =
                                elements.overrideEntry<Int>("rage", intUse) {
                                    name("rage")
                                    variable = kills
                                    during(Var.Value(true))
                                    result(Var.Value(5))
                                }
                            val renamed =
                                elements.overrideEntry<String>("renamed", textUse) {
                                    name("renamed")
                                    variable = title
                                    during(Var.Value(true))
                                    result(Var.Value("hunter"))
                                }
                            rage.id.toSkir() to renamed.id.toSkir()
                        }
                    }
                }
            }
        withSetup(content, catalog = chainCatalog) { (rage, renamed) ->
            val held = TypeDefinitionId.derived(rage, "T")
            // An editor stores a result as whatever the variable holds, so it stops fitting when that changes.
            val result = record(rage).fieldMap["result"].shouldBeInstanceOf<DataValue.NamedWrapper>().value
            val follows = DataValue.NamedWrapper(result.copy(actualType = result.actualType.copy(arguments = listOf(held.use()))))
            val edited =
                mapOf(
                    rage to
                        record(rage)
                            .with("result", follows)
                            .written(ValuePath.root.field("result").field("value"), DataValue.integer(7))
                            .with("variable", checkNotNull(record(renamed).fieldMap["variable"])),
                )
            shouldThrow<IllegalArgumentException> { views.capture().use { it.operationObservation(working(edited)) } }

            meanings(rage, edited = edited).getValue(held) shouldBe ContentTypeMeaning.SameAsWrapper(textUse)
        }
    }

    test("what a use of a book fills in has a field for each value the book leaves open, and waits for what is still open") {
        val content =
            setup("filled") {
                library {
                    val (width, gate) =
                        books.book("gate") {
                            val width =
                                pages.staticPage("state") {
                                    elements.definition<Int>("width", intUse) {
                                        name("width")
                                        value(Var.Value(3))
                                    }
                                }
                            reuse(Reusable(filled = listOf(FilledPerUse(Ref(width.id), required = true))))
                            width to handle
                        }
                    books.book("city") {
                        imports(Imports(books = listOf(BookImport(Ref(gate.id)))))
                        pages.sequencePage("story") {
                            elements.use("north", gate, useOf(filled(width.id, intUse, Var.Value(5)))).id.toSkir() to
                                (gate.id.toSkir() to width.id.value)
                        }
                    }
                }
            }
        withSetup(content, catalog = chainCatalog) { (use, reused) ->
            val (gate, width) = reused
            val given = TypeDefinitionId.derived(use, "T").use()

            meanings(use).fieldsOf(given).map { (name, _) -> name } shouldBe listOf(width)

            val unlinked = mapOf(use to record(use).with("book", DataValue.UNFILLED))
            meanings(use, edited = unlinked).getValue(given.id) shouldBe waitsFor(use, "book")

            // The one value the book leaves open does not say which it is, so the book is the place to go on.
            val filled = ValuePath.root.field("reuse").field("filled")
            val rows = record(gate).valueAt(filled)?.unwrapNamed().shouldBeInstanceOf<DataValue.ListValueWrapper>()
            val entry =
                filled
                    .item(
                        rows.value.items
                            .single()
                            .id,
                    ).field("entry")
            val halfFinished = mapOf(gate to record(gate).written(entry, DataValue.UNFILLED))
            meanings(use, edited = halfFinished).getValue(given.id) shouldBe
                ContentTypeMeaning.WaitsForWrapper(ValueLocation.of(gate, entry))
        }
    }

    test("a caller that saw an earlier state or another catalog is told the current one") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val board = commitBoard("scores", column("gold")).created()
            val earlier = request(listOf(board))
            commit(rename(board, "renamed")).shouldBeCommitted()

            resolve(earlier)
                .shouldBeInstanceOf<ResolveContentTypesResponse.StaleObservationErrorWrapper>()
                .value.actual shouldBe AuthoringObservationId(value = views.read { it.observationId })
            resolve(request(listOf(board)).copy(generation = CatalogGeneration(value = "previous")))
                .shouldBeInstanceOf<ResolveContentTypesResponse.CatalogChangedErrorWrapper>()
                .value.actualGeneration shouldBe generation
        }
    }

    test("a request about a resource that does not exist is refused with the reason") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val gone = commitBoard("gone", column("gold")).created()
            commit(delete(gone)).shouldBeCommitted()

            for (missing in listOf(gone, ResourceId(value = "never-saved"), ResourceId(value = ""))) {
                resolve(request(listOf(missing)))
                    .shouldBeInstanceOf<ResolveContentTypesResponse.InvalidErrorWrapper>()
                    .value.diagnostics
                    .single()
                    .code shouldBe "invalid_resolve"
            }
        }
    }
}

/** Asks this Realm over its route. */
private suspend fun RealmFixture.resolve(request: ResolveContentTypesRequest): ResolveContentTypesResponse =
    RouteFixture { address, _ -> communicatorRoutes { ContentTypeRoutes(views, address).register(this) } }
        .use { it.call(RealmRouteScope::contentTypes, request) }

/** A question about [resources] over the unsaved records [edited]. */
private fun RealmFixture.request(
    resources: List<ResourceId>,
    edited: Map<ResourceId, AuthoringRecord> = emptyMap(),
) = ResolveContentTypesRequest(generation = generation, context = readRequest(edited = edited).context, resources = resources)

/** What an editor holds that has not saved [edited] yet. */
private fun RealmFixture.working(edited: Map<ResourceId, AuthoringRecord>): WorkingObservation =
    readRequest(edited = edited).context.decodeWorkingContext()

/** What each type means that [resources] lead to, over the unsaved records [edited]. */
private suspend fun RealmFixture.meanings(
    vararg resources: ResourceId,
    edited: Map<ResourceId, AuthoringRecord> = emptyMap(),
): Map<TypeDefinitionId, ContentTypeMeaning> =
    resolve(request(resources.toList(), edited))
        .shouldBeInstanceOf<ResolveContentTypesResponse.ResolvedWrapper>()
        .value.types
        .associate { it.id to it.meaning }

private val TypeUse.id: TypeDefinitionId get() = shouldBeInstanceOf<TypeUse.NamedWrapper>().value.definition

/** The fields of the declaration [type] is answered as. */
private fun Map<TypeDefinitionId, ContentTypeMeaning>.fieldsOf(type: TypeUse): List<Pair<String, TypeUse>> =
    getValue(type.id)
        .shouldBeInstanceOf<ContentTypeMeaning.DeclaredWrapper>()
        .value.effectiveFields
        .map { it.key to checkNotNull(it.type.toUse { null }) }

private fun Map<TypeDefinitionId, ContentTypeMeaning>.unavailable(type: TypeUse): UnavailableContentType =
    getValue(type.id).shouldBeInstanceOf<ContentTypeMeaning.UnavailableWrapper>().value

private fun waitsFor(
    resource: ResourceId,
    field: String,
) = ContentTypeMeaning.WaitsForWrapper(ValueLocation.of(resource, ValuePath.root.field(field)))

/** The record of [board] with [columns] instead, not applied. */
private fun RealmFixture.withColumns(
    board: ResourceId,
    vararg columns: FixtureColumn,
): AuthoringRecord {
    val selection = TypeSelection(definition = FixtureBoardDefinition.id, arguments = emptyList())
    return record(board).with("columns", checkNotNull(encoder.record(selection, board("edited", *columns)).fieldMap["columns"]))
}

/** The record of [alias] with the link of [other] instead, not applied. */
private fun RealmFixture.linkedAs(
    other: ResourceId,
    alias: ResourceId,
): AuthoringRecord = record(alias).with("board", checkNotNull(record(other).fieldMap["board"]))

/** This record with [value] at [path] instead. */
private fun AuthoringRecord.written(
    path: ValuePath,
    value: DataValue,
): AuthoringRecord {
    val replaced = DataValue.RecordWrapper(payload).writeField(path, value).shouldBeInstanceOf<ValueReplacement.Replaced>()
    return copy(
        fields =
            replaced.value
                .shouldBeInstanceOf<DataValue.RecordWrapper>()
                .value.fields,
    )
}
