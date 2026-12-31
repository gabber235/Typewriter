package com.typewritermc.realm.edit

import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.edit.itemsOrNull
import com.typewritermc.identity.PrincipalId
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.generated.authoringServiceEditCommit
import com.typewritermc.protocol.transport.generated.authoringServiceEditUndo
import com.typewritermc.realm.authoring.AuthoringSeed
import com.typewritermc.realm.authoring.TEST_DEFINITIONS
import com.typewritermc.realm.authoring.location
import com.typewritermc.realm.authoring.record
import com.typewritermc.realm.authoring.renameEdit
import com.typewritermc.realm.routes.authoringRoutes
import com.typewritermc.realm.testing.AUTHOR
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.conflictingFacts
import com.typewritermc.realm.testing.receipt
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.shouldBeInvalid
import com.typewritermc.realm.testing.submissionOf
import com.typewritermc.realm.testing.text
import com.typewritermc.realm.testing.undoReceipt
import com.typewritermc.realm.testing.value
import com.typewritermc.testkit.cases
import com.typewritermc.types.integer
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.CommitPreparedEditRequest
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.EditSubmission
import skirout.editor.v1.authoring.QueryAuthoringSubmissionResponse
import skirout.editor.v1.authoring.UndoAuthoringCommitRequest
import skirout.editor.v1.authoring.UndoAuthoringCommitResponse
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

    // How many commits a realm whose window runs out in a test remembers: the real number only at night.
    val kept = cases(16, COMMITS_KEPT)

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
            RealmFixture.surreal(catalog, mapOf(quest to initial), commitsKept = kept).use { realm ->
                val save = renameEdit(realm.generation, quest, initial)
                val first = submissionOf(attempt, realm.owner.window)
                realm.commit(save, first).shouldBeCommitted()
                val back = renameEdit(realm.generation, quest, initial, expected = "Story", next = "Quest")
                val second = submissionOf(SubmissionKey("oldest-kept"), realm.owner.window)
                val oldest = realm.commit(back, second).receipt().commit
                realm.saveCounts(kept - 2)
                val last = realm.prepare(listOf(EditIntent.createSetValue(at = title, value = DataValue.StringValueWrapper("Quest"))))
                val third = submissionOf(SubmissionKey("newest"), realm.owner.window)
                val newest = realm.commit(last, third).receipt().commit
                if (restarts) realm.restart()
                val saved = realm.resources

                realm.history().map { it.id }.let { remembered ->
                    remembered.size shouldBe kept
                    listOf(remembered.first(), remembered.last()) shouldBe listOf(newest, oldest)
                }
                realm.commit(back, second).receipt().commit shouldBe oldest
                realm.commit(last, third).receipt().commit shouldBe newest
                realm.commit(save, first) shouldBe CommitPreparedEditResponse.UNKNOWN_SUBMISSION_ERROR

                realm.resources shouldBe saved
                realm.history().size shouldBe kept
            }
        }
    }

    test("a save first sent on a baseline whose window is retired is unknown, and saves once made on a fresh one") {
        RealmFixture.surreal(catalog, mapOf(quest to initial), commitsKept = kept).use { realm ->
            val stale = submissionOf(attempt, realm.owner.window)
            realm.saveCounts(kept + 1)
            val save = renameEdit(realm.generation, quest, initial)

            realm.commit(save, stale) shouldBe CommitPreparedEditResponse.UNKNOWN_SUBMISSION_ERROR
            realm.resources.getValue(quest).text("name") shouldBe "Quest"

            realm.commit(save, submissionOf(SubmissionKey("save-2"), realm.owner.window)).shouldBeCommitted()
            realm.resources.getValue(quest).text("name") shouldBe "Story"
        }
    }

    test("asking after a save only reads: it finds the commit, says none was made, or that nothing can tell") {
        RealmFixture.surreal(catalog, mapOf(quest to initial), commitsKept = kept).use { realm ->
            val window = realm.owner.window
            val save = renameEdit(realm.generation, quest, initial)
            val before = realm.history()

            realm.lookup(save, submissionOf(attempt, window)) shouldBe QueryAuthoringSubmissionResponse.NOT_COMMITTED

            realm.resources.getValue(quest) shouldBe initial
            realm.history() shouldBe before
            realm.owner.window shouldBe window

            val made = realm.commit(save, submissionOf(attempt, window)).receipt().commit
            val found = realm.lookup(save, submissionOf(attempt, window))
            found.shouldBeInstanceOf<QueryAuthoringSubmissionResponse.CommittedWrapper>().value.id shouldBe made
            realm.lookup(save, submissionOf(attempt, window), engine) shouldBe QueryAuthoringSubmissionResponse.NOT_COMMITTED

            realm.saveCounts(kept + 1)
            val later = realm.history()
            realm.lookup(save, submissionOf(attempt, window)) shouldBe QueryAuthoringSubmissionResponse.UNKNOWN_SUBMISSION_ERROR
            realm.history() shouldBe later
        }
    }

    test("asking after a save whose receipt is gone never answers with a later save under the same key") {
        RealmFixture.surreal(catalog, mapOf(quest to initial), commitsKept = kept).use { realm ->
            val old = submissionOf(attempt, realm.owner.window)
            val save = renameEdit(realm.generation, quest, initial)
            realm.commit(save, old).shouldBeCommitted()
            realm.saveCounts(kept)
            val reused = submissionOf(attempt, realm.owner.window)
            val later = renameEdit(realm.generation, quest, initial, expected = "Story", next = "Later")
            val made = realm.commit(later, reused).receipt().commit

            realm.lookup(save, old) shouldBe QueryAuthoringSubmissionResponse.UNKNOWN_SUBMISSION_ERROR
            realm.lookup(save, reused) shouldBe QueryAuthoringSubmissionResponse.NOT_COMMITTED
            realm
                .lookup(later, reused)
                .shouldBeInstanceOf<QueryAuthoringSubmissionResponse.CommittedWrapper>()
                .value.id shouldBe made
            realm.commit(later, reused).receipt().commit shouldBe made
        }
    }

    test("asking after a save works while the Realm cannot write") {
        val storage = MemoryAuthoringStorage(AuthoringSeed(mapOf(quest to initial)))
        RealmFixture.of(catalog, storage = storage).use { realm ->
            storage.failBeforeWrite = true

            val save = renameEdit(realm.generation, quest, initial)

            realm.lookup(save, submissionOf(attempt, realm.owner.window)) shouldBe QueryAuthoringSubmissionResponse.NOT_COMMITTED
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

    test("each commit is announced once when it is saved, and a resend, a refusal and a repeated undo announce nothing") {
        RealmFixture.surreal(catalog, mapOf(quest to initial)).use { realm ->
            val before = realm.announced.size
            val save = renameEdit(realm.generation, quest, initial, next = "Story")
            val submission = submissionOf(attempt, realm.owner.window)
            val made = realm.commit(save, submission).receipt().commit
            realm.commit(save, submission).receipt().commit shouldBe made
            realm.commit(save).conflictingFacts()
            val undone = realm.undo(made).undoReceipt().commit
            realm.undo(made).shouldBeInstanceOf<UndoAuthoringCommitResponse.AlreadyUndoneErrorWrapper>()

            realm.announced.drop(before) shouldBe realm.history().take(2).reversed()
            realm.announced.takeLast(2).map { it.id } shouldBe listOf(made, undone)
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

    for ((what, spoil) in listOf<Pair<String, (EditSubmission, SkirPrincipalId) -> EditSubmission>>(
        "initiator" to { submission, who -> submission.copy(initiatedBy = who) },
        "participant" to { submission, who -> submission.copy(participants = submission.participants + who) },
    )) {
        test("an edit or an undo whose $what has a blank kind or id is invalid and leaves no history") {
            RealmFixture.surreal(catalog, mapOf(quest to initial)).use { realm ->
                realm.authoringRoutes().use { wire ->
                    val player = SkirPrincipalId(kind = "a_kind_from_later", id = "player")
                    val good = submissionOf(attempt, realm.owner.window).copy(initiatedBy = player, participants = listOf(player))
                    val save = CommitPreparedEditRequest(edit = renameEdit(realm.generation, quest, initial), submission = good)
                    val made = wire.callAsService("engine_one", RealmServiceRouteScope::authoringServiceEditCommit, save).receipt().commit
                    val history = realm.history()

                    for (blank in listOf(player.copy(kind = ""), player.copy(id = " "))) {
                        val bad = spoil(good.copy(key = "spoiled", window = realm.owner.window), blank)
                        wire
                            .callAsService("engine_one", RealmServiceRouteScope::authoringServiceEditCommit, save.copy(submission = bad))
                            .shouldBeInvalid("invalid_submission")
                        wire
                            .callAsService(
                                "engine_one",
                                RealmServiceRouteScope::authoringServiceEditUndo,
                                UndoAuthoringCommitRequest(commit = made, submission = bad),
                            ).shouldBeInstanceOf<UndoAuthoringCommitResponse.InvalidErrorWrapper>()
                    }

                    realm.history() shouldBe history
                }
            }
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
