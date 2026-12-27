package com.typewritermc.realm.edit

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.patch
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.events.EventDefinition
import com.typewritermc.identity.PrincipalId
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.LibraryDefinition
import com.typewritermc.library.title
import com.typewritermc.realm.authoring.TEST_DEFINITIONS
import com.typewritermc.realm.authoring.listItemAt
import com.typewritermc.realm.authoring.location
import com.typewritermc.realm.authoring.record
import com.typewritermc.realm.authoring.renameEdit
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.commitDefinition
import com.typewritermc.realm.testing.computed
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.plainType
import com.typewritermc.realm.testing.plainVar
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.setVar
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.staticPage
import com.typewritermc.realm.testing.text
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.undoReceipt
import com.typewritermc.realm.testing.value
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.testing.routes.FixtureNameAskedDefinition
import com.typewritermc.testkit.definitions
import com.typewritermc.types.Ref
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.integer
import com.typewritermc.types.named
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.namedUse
import com.typewritermc.types.qualified
import com.typewritermc.types.record
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.AuthoringCommitId
import skirout.editor.v1.authoring.CommitFieldEditRequest
import skirout.editor.v1.authoring.CommitFieldEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.FieldEditAsk
import skirout.editor.v1.authoring.FieldEditBasis
import skirout.editor.v1.authoring.FieldFill
import skirout.editor.v1.authoring.UndoAuthoringCommitResponse
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import skirout.kernel.v1.session_id.EngineId
import skirout.kernel.v1.principal_id.PrincipalId as SkirPrincipalId

/** A value a server gave for one field, saved for the user who asked for it, on a Realm that stores into SurrealDB. */
val FieldEditTest by testSuite {
    val quest = ResourceId(value = "quest")
    val title = location(quest, "name")
    val initial = record(name = "Quest", count = 1, numbers = listOf("a" to 1, "b" to 2))
    val catalog =
        DefinitionCatalog(
            TEST_DEFINITIONS +
                StandardTypes.definitions.filter { it.id == StandardTypes.BoundPath.id } +
                EventDefinition.definition +
                definitions {
                    val event = listOf(EventDefinition.id.namedTemplate())
                    record(NAME_ASKED, parents = event) { field("into", placeOf(textUse).toTemplate()) }
                    record(COUNT_ASKED, parents = event) { field("into", placeOf(intUse).toTemplate()) }
                    record(NOTE) { field("into", placeOf(textUse).toTemplate()) }
                },
        )
    val player = SkirPrincipalId(kind = PrincipalId.USER, id = "player")

    /** Runs [story] on a Realm that saved the quest. */
    fun fieldTest(
        name: String,
        story: suspend RealmFixture.() -> Unit,
    ) = test(name) { RealmFixture.surreal(catalog, mapOf(quest to initial)).use { it.story() } }

    fieldTest("a player's name is saved in the field as an edit of the user, who alone can undo it") {
        val before = history().size

        val made = fill(filling(title, textUse, string("Steve"))).commit()

        resources.getValue(quest).text("name") shouldBe "Steve"
        history().size shouldBe before + 1
        val actor = history().first().actor
        actor.principal shouldBe player
        actor.filled shouldBe FieldFill(service = service(HOST), engine = EngineId(value = "paper"), event = NAME_ASKED)

        undo(made, caller = player.copy(id = "other")) shouldBe UndoAuthoringCommitResponse.FORBIDDEN_ERROR
        undo(made, caller = service(HOST)) shouldBe UndoAuthoringCommitResponse.FORBIDDEN_ERROR
        resources.getValue(quest).text("name") shouldBe "Steve"
        undo(made, caller = player).undoReceipt()
        resources.getValue(quest) shouldBe initial
    }

    fieldTest("a value for a field someone changed since the click is a conflict and saves nothing") {
        val asked = filling(title, textUse, string("Steve"))
        commit(renameEdit(generation, quest, initial, next = "Concurrent")).shouldBeCommitted()
        val saved = history()

        fill(asked).shouldBeInstanceOf<CommitFieldEditResponse.ConflictErrorWrapper>()

        resources.getValue(quest).text("name") shouldBe "Concurrent"
        history() shouldBe saved
    }

    fieldTest("a host that does not say what the user saw saves nothing") {
        val asked = filling(title, textUse, string("Steve"))

        val blind = asked.copy(ask = asked.ask.copy(basis = asked.ask.basis.copy(expectations = emptyList())))
        fill(blind).refusedFor() shouldBe setOf("missing_expectation")

        resources.getValue(quest) shouldBe initial
    }

    fieldTest("a value of another type than the field takes is refused, whatever type it is said to have") {
        val saved = history()

        fill(filling(title, intUse, DataValue.integer(5))).refusedFor() shouldBe setOf("field_type_changed")
        fill(filling(title, textUse, DataValue.integer(5))).shouldBeInstanceOf<CommitFieldEditResponse.RejectedErrorWrapper>()

        resources.getValue(quest) shouldBe initial
        history() shouldBe saved
    }

    fieldTest("a user or an engine that may not edit, or cannot be checked, saves nothing") {
        val asked = filling(title, textUse, string("Steve"))
        val saved = history()
        val problem = invalidRequest("not_member", "The user left.")

        fill(asked, FieldEditStanding.Forbidden(problem)) shouldBe CommitFieldEditResponse.ForbiddenErrorWrapper(problem)
        fill(asked, FieldEditStanding.Unverified) shouldBe CommitFieldEditResponse.UNVERIFIED_ERROR

        history() shouldBe saved
        resources.getValue(quest) shouldBe initial
        fill(asked).commit()
        resources.getValue(quest).text("name") shouldBe "Steve"
    }

    fieldTest("an ask that was saved answers with its commit, whatever its value and its user are now, and its key saves no other ask") {
        val asked = filling(title, textUse, string("Steve"))
        val made = fill(asked).commit()
        val saved = history()

        fill(asked).commit() shouldBe made
        fill(asked.copy(value = string("Alex"), engine = EngineId(value = "other"))).commit() shouldBe made
        fill(asked, FieldEditStanding.Forbidden(invalidRequest("not_member", "The user left."))).commit() shouldBe made
        fill(asked, FieldEditStanding.Unverified).commit() shouldBe made
        fill(filling(title, textUse, string("Alex"))).invalidFor() shouldBe listOf("submission_reused")

        history() shouldBe saved
        resources.getValue(quest).text("name") shouldBe "Steve"
    }

    fieldTest("a value for something that is no event of the realm's types is refused and saves nothing") {
        val saved = history()
        val into = place(title, textUse)

        for (event in listOf(
            asks(NOTE, into),
            asks(TypeDefinitionId.qualified("test", "Unheard"), into),
            asks(COUNT_ASKED, into),
            into,
        )) {
            val asked = filling(title, textUse, string("Steve"))
            fill(asked.copy(ask = asked.ask.copy(event = event))).invalidFor() shouldBe listOf("invalid_event")
        }

        history() shouldBe saved
        resources.getValue(quest) shouldBe initial
    }

    fieldTest("a value for a row follows the row when it moves, and conflicts once the row is gone") {
        val numbers = location(quest, "numbers")
        val row = listItemAt(quest, "numbers", "a")
        val moved = filling(row, intUse, DataValue.integer(7), key = "moved")
        commit(EditIntent.createMove(at = numbers, item = ItemId(value = "a"), after = ItemId(value = "b"))).shouldBeCommitted()

        fill(moved).commit()

        resources.getValue(quest) shouldBe record(name = "Quest", count = 1, numbers = listOf("b" to 2, "a" to 7))
        val gone = filling(row, intUse, DataValue.integer(8), key = "gone")
        commit(EditIntent.createRemove(at = numbers, item = ItemId(value = "a"))).shouldBeCommitted()
        val saved = resources
        fill(gone).shouldBeInstanceOf<CommitFieldEditResponse.ConflictErrorWrapper>()
        resources shouldBe saved
    }

    test("a value for a field that holds a formula replaces the formula, and undoing it brings the formula back") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val holder = commitDefinition("holder", plainType(textUse)) { plainVar(it.use, string("smith")) }.created()
            commit(setVar(holder, textUse, computed("\"jones\""))).shouldBeCommitted()
            val formula = record(holder)
            val at = ValueLocation.of(holder).field("value")

            val asked = filling(at, textUse, string("Steve"), stored = plainVar(textUse, string("Steve")))

            val made = fill(asked.copy(ask = asked.ask.copy(event = asks(FixtureNameAskedDefinition.id, place(at, textUse))))).commit()

            value(holder, "value") shouldBe plainVar(textUse, string("Steve"))
            undo(made, caller = player).undoReceipt()
            record(holder) shouldBe formula
        }
    }

    test("a value for a configured field is saved in the override it names, and undoing it brings the old override back") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val scope = ConfigurationScope.Managed(Ref(singleOf(LibraryDefinition.id).toResourceId()))
            commit(*layer("local", scope, BookDefinition, bookTitled("Quest")).toTypedArray()).shouldBeCommitted()
            val local = ResourceId(value = "local")
            val overridden = resources
            val at = ValueLocation.of(local).field("values").field("title")

            val asked = filling(at, textUse, string("Steve"))
            val made = fill(asked.copy(ask = asked.ask.copy(event = asks(FixtureNameAskedDefinition.id, place(at, textUse))))).commit()

            views.read { it.facts.value(at) } shouldBe string("Steve")
            resources - local shouldBe overridden - local
            undo(made, caller = player).undoReceipt()
            resources shouldBe overridden
        }
    }
}

private const val HOST = "realm_host"

private fun bookTitled(name: String) = BookDefinition.patch { title(name) }

private val NAME_ASKED = TypeDefinitionId.qualified("test", "NameAsked")
private val COUNT_ASKED = TypeDefinitionId.qualified("test", "CountAsked")

/** Holds the address of a field and is no event. */
private val NOTE = TypeDefinitionId.qualified("test", "Note")

private fun service(id: String) = SkirPrincipalId(kind = PrincipalId.SERVICE, id = id)

private fun string(value: String): DataValue = DataValue.StringValueWrapper(value)

private fun placeOf(type: TypeUse): TypeUse = StandardTypes.BoundPath.id.use(listOf(type))

/** The field [at] as an event names it, for a value of [type]. */
private fun place(
    at: ValueLocation,
    type: TypeUse,
): DataValue = DataValue.named(StandardTypes.BoundPath.id.namedUse(listOf(type)), DataValue.ValueLocationWrapper(at))

private fun asks(
    event: TypeDefinitionId,
    into: DataValue,
): DataValue = DataValue.named(event.namedUse(), DataValue.record("into" to into))

/** Saves [request] as the commit route does once it found the [standing] of its user. */
private suspend fun RealmFixture.fill(
    request: CommitFieldEditRequest,
    standing: FieldEditStanding = FieldEditStanding.Allowed,
): CommitFieldEditResponse = owner.commitField(request, EditAttempt.filling(service(HOST), request), standing)

private fun CommitFieldEditResponse.commit(): AuthoringCommitId = shouldBeInstanceOf<CommitFieldEditResponse.CommittedWrapper>().value

private fun CommitFieldEditResponse.refusedFor(): Set<String> =
    shouldBeInstanceOf<CommitFieldEditResponse.RejectedErrorWrapper>().value.mapTo(mutableSetOf()) { it.code }

private fun CommitFieldEditResponse.invalidFor(): List<String> =
    shouldBeInstanceOf<CommitFieldEditResponse.InvalidErrorWrapper>().value.diagnostics.map { it.code }

/**
 * What the host submits when a server gave [value] for the field [at], for a user who looked at what is saved now. The
 * panel guards the edit as one that writes [stored] there.
 */
private fun RealmFixture.filling(
    at: ValueLocation,
    type: TypeUse,
    value: DataValue,
    stored: DataValue = value,
    key: String = "fill",
): CommitFieldEditRequest {
    val seen = prepare(listOf(EditIntent.createSetValue(at = at, value = stored)))
    return CommitFieldEditRequest(
        user = "player",
        ask =
            FieldEditAsk(
                key = key,
                basis = FieldEditBasis(catalog = seen.catalog, window = owner.window, expectations = seen.expectations),
                event = asks(if (type == intUse) COUNT_ASKED else NAME_ASKED, place(at, type)),
            ),
        value = value,
        engine = EngineId(value = "paper"),
    )
}
