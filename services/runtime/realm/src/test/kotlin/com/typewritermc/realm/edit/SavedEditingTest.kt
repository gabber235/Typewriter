package com.typewritermc.realm.edit

import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.edit.itemsOrNull
import com.typewritermc.identity.PrincipalId
import com.typewritermc.realm.authoring.AuthoringSeed
import com.typewritermc.realm.authoring.TEST_DEFINITIONS
import com.typewritermc.realm.authoring.location
import com.typewritermc.realm.authoring.record
import com.typewritermc.realm.authoring.renameEdit
import com.typewritermc.realm.testing.AUTHOR
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.conflictingFacts
import com.typewritermc.realm.testing.receipt
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.submissionOf
import com.typewritermc.realm.testing.text
import com.typewritermc.realm.testing.value
import com.typewritermc.types.integer
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.QueryAuthoringSubmissionResponse
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.kernel.v1.resource_id.ResourceId
import skirout.kernel.v1.principal_id.PrincipalId as SkirPrincipalId

/** EDIT-1: saved editing on a Realm that stores into SurrealDB. */
val SavedEditingTest by testSuite {
    val quest = ResourceId(value = "quest")
    val initial = record(name = "Quest", count = 1)
    val title = location(quest, "name")
    val catalog = DefinitionCatalog(TEST_DEFINITIONS)
    val attempt = SubmissionKey("save-1")
    val engine = SkirPrincipalId(kind = PrincipalId.SERVICE, id = "engine_one")

    /** Saves a new count [times] times, as other work in the Realm does. */
    suspend fun RealmFixture.saveCounts(times: Int) =
        repeat(times) { count ->
            commit(EditIntent.createSetValue(at = location(quest, "count"), value = DataValue.integer((count + 2).toBigInteger())))
                .shouldBeCommitted()
        }

    test("a concurrent edit wins over a capture that is saved later") {
        RealmFixture.surreal(catalog, mapOf(quest to initial)).use { realm ->
            val captured = renameEdit(realm.generation, quest, initial, next = "Captured")
            realm.commit(renameEdit(realm.generation, quest, initial, next = "Concurrent")).shouldBeCommitted()

            realm.commit(captured, attempt).conflictingFacts() shouldBe
                listOf(EditExpectation.createValue(at = title, expected = DataValue.StringValueWrapper("Concurrent")))

            realm.resources.getValue(quest).text("name") shouldBe "Concurrent"
        }
    }

    test("a save resent after its reply was lost is one history item and answers the commit it made") {
        RealmFixture.surreal(catalog, mapOf(quest to initial)).use { realm ->
            val before = realm.history().size
            val save = renameEdit(realm.generation, quest, initial)
            val made = realm.commit(save, attempt).receipt().commit
            realm.commit(renameEdit(realm.generation, quest, initial, expected = "Story", next = "Tale")).shouldBeCommitted()
            realm.restart()

            val resent = realm.commit(save, attempt).receipt()

            resent.commit shouldBe made
            resent.state.resources
                .single { it.id == quest }
                .content
                .text("name") shouldBe "Tale"
            realm.history().size shouldBe before + 2
            realm.history().count { it.id == made } shouldBe 1
        }
    }

    for (restarts in listOf(false, true)) {
        test(
            "a save resent after its receipt is gone${if (restarts) " and a restart" else ""} is unknown, even when its guards hold once more",
        ) {
            RealmFixture.surreal(catalog, mapOf(quest to initial)).use { realm ->
                val save = renameEdit(realm.generation, quest, initial)
                realm.commit(save, attempt).shouldBeCommitted()
                realm.commit(renameEdit(realm.generation, quest, initial, expected = "Story", next = "Quest")).shouldBeCommitted()
                realm.saveCounts(COMMITS_KEPT)
                if (restarts) realm.restart()
                val saved = realm.resources

                realm.commit(save, attempt) shouldBe CommitPreparedEditResponse.UNKNOWN_SUBMISSION_ERROR

                realm.resources shouldBe saved
            }
        }
    }

    test("a save first sent on a baseline whose window is retired is unknown, and saves once made on a fresh one") {
        RealmFixture.surreal(catalog, mapOf(quest to initial)).use { realm ->
            val stale = submissionOf(attempt, realm.owner.window)
            realm.saveCounts(COMMITS_KEPT + 1)
            val save = renameEdit(realm.generation, quest, initial)

            realm.commit(save, stale) shouldBe CommitPreparedEditResponse.UNKNOWN_SUBMISSION_ERROR
            realm.resources.getValue(quest).text("name") shouldBe "Quest"

            realm.commit(save, submissionOf(SubmissionKey("save-2"), realm.owner.window)).shouldBeCommitted()
            realm.resources.getValue(quest).text("name") shouldBe "Story"
        }
    }

    test("asking after a save only reads: it finds the commit, says none was made, or that nothing can tell") {
        RealmFixture.surreal(catalog, mapOf(quest to initial)).use { realm ->
            val window = realm.owner.window
            val save = renameEdit(realm.generation, quest, initial)
            val before = realm.history()

            realm.owner.submission(AUTHOR, attempt, window) shouldBe QueryAuthoringSubmissionResponse.NOT_COMMITTED

            realm.resources.getValue(quest) shouldBe initial
            realm.history() shouldBe before
            realm.owner.window shouldBe window

            val made = realm.commit(save, submissionOf(attempt, window)).receipt().commit
            val found = realm.owner.submission(AUTHOR, attempt, window)
            found.shouldBeInstanceOf<QueryAuthoringSubmissionResponse.CommittedWrapper>().value.id shouldBe made
            realm.owner.submission(engine, attempt, window) shouldBe QueryAuthoringSubmissionResponse.NOT_COMMITTED

            realm.saveCounts(COMMITS_KEPT + 1)
            val later = realm.history()
            realm.owner.submission(AUTHOR, attempt, window) shouldBe QueryAuthoringSubmissionResponse.UNKNOWN_SUBMISSION_ERROR
            realm.history() shouldBe later
        }
    }

    test("asking after a save works while the Realm cannot write") {
        val storage = MemoryAuthoringStorage(AuthoringSeed(mapOf(quest to initial)))
        RealmFixture.of(catalog, storage = storage).use { realm ->
            storage.failBeforeWrite = true

            realm.owner.submission(AUTHOR, attempt, realm.owner.window) shouldBe QueryAuthoringSubmissionResponse.NOT_COMMITTED
        }
    }

    test("recovering the first of two concurrent inserts after losing its reply leaves exactly two items") {
        RealmFixture.surreal(catalog, mapOf(quest to initial)).use { realm ->
            fun insert(id: String) =
                realm.prepare(
                    listOf(
                        EditIntent.createInsert(
                            at = location(quest, "numbers"),
                            after = null,
                            item = ListItem(id = ItemId(value = id), value = DataValue.integer(7.toBigInteger())),
                        ),
                    ),
                )
            val first = insert("first")
            val second = insert("second")
            val made = realm.commit(first, attempt).receipt().commit
            realm.commit(second).shouldBeCommitted()

            realm.commit(first, attempt).receipt().commit shouldBe made

            realm.resources
                .getValue(quest)
                .numbers()
                .toSet() shouldBe setOf("first", "second")
            realm.resources
                .getValue(quest)
                .numbers()
                .size shouldBe 2
        }
    }

    test("the same key from two callers names two saves, each in history under who made it") {
        RealmFixture.surreal(catalog, mapOf(quest to initial)).use { realm ->
            val window = realm.owner.window
            val other = SkirPrincipalId(kind = PrincipalId.SERVICE, id = "engine_two")
            val names = listOf(engine to "One", other to "Two", AUTHOR to "Three")
            var saved = "Quest"

            val commits =
                names.map { (caller, name) ->
                    val edit = renameEdit(realm.generation, quest, initial, expected = saved, next = name)
                    saved = name
                    realm.commit(edit, submissionOf(attempt, window), caller).receipt().commit
                }

            commits.toSet().size shouldBe 3
            realm.history().take(3).map { it.id to it.actor.principal } shouldBe commits.zip(names.map { it.first }).reversed()
        }
    }

    test("an engine saves for the player who asked, and a user cannot name anyone else") {
        RealmFixture.surreal(catalog, mapOf(quest to initial)).use { realm ->
            val player = SkirPrincipalId(kind = PrincipalId.MINECRAFT, id = "player")
            val submission = submissionOf(attempt, realm.owner.window).copy(initiatedBy = player, participants = listOf(player))
            val save = renameEdit(realm.generation, quest, initial)

            realm.commit(save, submission, AUTHOR) shouldBe CommitPreparedEditResponse.FORBIDDEN_ERROR
            realm.resources.getValue(quest) shouldBe initial

            realm.commit(save, submission, engine).shouldBeCommitted()
            val actor = realm.history().first().actor
            actor.principal shouldBe engine
            actor.initiatedBy shouldBe player
            actor.participants shouldBe listOf(player)
        }
    }

    test("a scoped reply holds the resources it names and which of them are gone") {
        val other = ResourceId(value = "other")
        val gone = ResourceId(value = "gone")
        RealmFixture.surreal(catalog, mapOf(quest to initial, other to initial)).use { realm ->
            val scope = AuthoringScope.ResourcesWrapper(listOf(quest, gone))
            val state =
                realm
                    .commit(renameEdit(realm.generation, quest, initial), submissionOf(attempt, realm.owner.window, scope))
                    .shouldBeCommitted()

            state.resources.map { it.id to it.content.text("name") } shouldBe listOf(quest to "Story")
            state.absent shouldBe listOf(gone)
            state.window shouldBe realm.owner.window
        }
    }
}

/** The ids of the items of the `numbers` list, in order. */
internal fun AuthoringRecord.numbers(): List<String> = value("numbers").itemsOrNull().orEmpty().map { it.id.value }
