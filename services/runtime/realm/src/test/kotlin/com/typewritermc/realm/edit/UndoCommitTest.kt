package com.typewritermc.realm.edit

import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.edit.itemsOrNull
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.identity.PrincipalId
import com.typewritermc.realm.authoring.TEST_DEFINITIONS
import com.typewritermc.realm.authoring.listItemAt
import com.typewritermc.realm.authoring.location
import com.typewritermc.realm.authoring.record
import com.typewritermc.realm.testing.AUTHOR
import com.typewritermc.realm.testing.DefinitionCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.conflicts
import com.typewritermc.realm.testing.made
import com.typewritermc.realm.testing.receipt
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.submissionOf
import com.typewritermc.realm.testing.text
import com.typewritermc.realm.testing.undoReceipt
import com.typewritermc.realm.testing.value
import com.typewritermc.types.integer
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.AuthoringCommitId
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.UndoAuthoringCommitResponse
import skirout.editor.v1.authoring.UndoConflict
import skirout.editor.v1.authoring.UndoObstacle
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import skirout.kernel.v1.principal_id.PrincipalId as SkirPrincipalId

val UndoCommitTest by testSuite {
    val quest = ResourceId(value = "quest")
    val title = location(quest, "name")
    val numbers = location(quest, "numbers")
    val seed = mapOf(quest to record(name = "Quest", count = 1, numbers = listOf("a" to 1, "b" to 2)))
    val catalog = DefinitionCatalog(TEST_DEFINITIONS)

    fun rename(name: String) = EditIntent.createSetValue(at = title, value = DataValue.StringValueWrapper(name))

    fun number(value: Int) = DataValue.integer(value.toBigInteger())

    test("an undo puts the old value back as a new commit that names the one it undoes") {
        RealmFixture.of(catalog, seed).use { realm ->
            val renamed = realm.made(rename("Story"))

            val undone = realm.undo(renamed).undoReceipt()

            realm.resources shouldBe seed
            val latest = realm.history().first()
            latest.id shouldBe undone.commit
            latest.undoes shouldBe renamed
        }
    }

    test("an undo keeps unrelated edits made since, in the same resource and the same list") {
        RealmFixture.of(catalog, seed).use { realm ->
            val changed = realm.made(EditIntent.createSetValue(at = listItemAt(quest, "numbers", "b"), value = number(20)))
            realm
                .commit(
                    rename("Story"),
                    EditIntent.createInsert(at = numbers, after = null, item = ListItem(id = ItemId(value = "front"), value = number(0))),
                    EditIntent.createSetValue(at = listItemAt(quest, "numbers", "a"), value = number(10)),
                ).shouldBeCommitted()

            realm.undo(changed).undoReceipt()

            val saved = realm.resources.getValue(quest)
            saved.text("name") shouldBe "Story"
            saved.value("numbers").itemsOrNull()?.map { it.id.value to it.value } shouldBe
                listOf("front" to number(0), "a" to number(10), "b" to number(2))
        }
    }

    test("an undo refuses a value changed and changed back since, naming the latest commit in its way") {
        RealmFixture.of(catalog, seed).use { realm ->
            val renamed = realm.made(rename("Story"))
            realm.made(rename("Tale"))
            val back = realm.made(rename("Story"))
            val saved = realm.resources

            realm.undo(renamed).conflicts().first() shouldBe UndoConflict(at = title, obstacle = UndoObstacle.ChangedByWrapper(back))

            realm.resources shouldBe saved
        }
    }

    test("undoing the newer changes first frees the older one, and undoing an undo does the change again") {
        RealmFixture.of(catalog, seed).use { realm ->
            val renamed = realm.made(rename("Story"))
            val again = realm.made(rename("Tale"))

            realm.undo(again).undoReceipt()
            val undone = realm.undo(renamed).undoReceipt().commit
            realm.resources shouldBe seed

            realm.undo(undone).undoReceipt()
            realm.resources.getValue(quest).text("name") shouldBe "Story"
        }
    }

    test("a commit is undone once") {
        RealmFixture.of(catalog, seed).use { realm ->
            val renamed = realm.made(rename("Story"))
            val undone = realm.undo(renamed).undoReceipt().commit

            realm.undo(renamed) shouldBe UndoAuthoringCommitResponse.AlreadyUndoneErrorWrapper(undone)
        }
    }

    test("a save that changed nothing is undone at most once, and only a resend answers again") {
        RealmFixture.of(catalog, seed).use { realm ->
            val same = realm.made(rename("Quest"))
            realm.history().first().changes shouldBe emptyList()
            val first = submissionOf(SubmissionKey("first"), realm.owner.window)
            val undone = realm.undo(same, first).undoReceipt().commit
            val history = realm.history()

            realm.undo(same) shouldBe UndoAuthoringCommitResponse.AlreadyUndoneErrorWrapper(undone)

            realm.history() shouldBe history
            realm.undo(same, first).undoReceipt().commit shouldBe undone
        }
    }

    test("undoing the first value of a field leaves it unset, and undoing its removal brings the value back") {
        val unset = seed.getValue(quest).let { it.copy(fields = it.fields.filterNot { field -> field.name == "count" }) }
        RealmFixture.of(catalog, mapOf(quest to unset)).use { realm ->
            val before = realm.resources.getValue(quest)
            val filled = realm.made(EditIntent.createSetValue(at = location(quest, "count"), value = number(0)))
            val set = realm.resources.getValue(quest)

            realm.undo(filled).undoReceipt()
            realm.resources.getValue(quest) shouldBe before

            realm.made(EditIntent.createSetValue(at = location(quest, "count"), value = number(0)))
            val removed = realm.made(EditIntent.UnsetFieldWrapper(location(quest, "count")))
            realm.undo(removed).undoReceipt()
            realm.resources.getValue(quest) shouldBe set
        }
    }

    test("a removed item comes back where it was, and not once the item it stood after is gone") {
        RealmFixture.of(catalog, seed).use { realm ->
            val removed = realm.made(EditIntent.createRemove(at = numbers, item = ItemId(value = "b")))
            realm.undo(removed).undoReceipt()
            realm.resources shouldBe seed

            val again = realm.made(EditIntent.createRemove(at = numbers, item = ItemId(value = "b")))
            val anchor = realm.made(EditIntent.createRemove(at = numbers, item = ItemId(value = "a")))
            realm.undo(again).conflicts() shouldBe
                listOf(UndoConflict(at = listItemAt(quest, "numbers", "a"), obstacle = UndoObstacle.ChangedByWrapper(anchor)))
        }
    }

    test("undoing a creation refuses what was written into it since, and takes the links of its own commit with it") {
        val parent = ResourceId(value = "parent")
        val child = ResourceId(value = "child")
        RealmFixture.of(nodeCatalog(pairRelation()), mapOf(parent to node())).use { realm ->
            val created =
                realm.made(
                    EditIntent.createCreateResource(id = child, record = node()),
                    connect(PAIR_FIRST, at(parent, "first"), child),
                )
            val labelled = realm.made(EditIntent.createSetValue(at = at(child, "label"), value = DataValue.StringValueWrapper("Used")))

            realm.undo(created).conflicts() shouldBe
                listOf(UndoConflict(at = ValueLocation.of(child), obstacle = UndoObstacle.ChangedByWrapper(labelled)))

            realm.undo(labelled).undoReceipt()
            realm.undo(created).undoReceipt()
            realm.resources shouldBe mapOf(parent to node())
        }
    }

    test("undoing a creation refuses while a later link points at it") {
        val child = ResourceId(value = "child")
        val late = ResourceId(value = "late")
        RealmFixture.of(nodeCatalog(manyRelation()), mapOf(late to node())).use { realm ->
            val created = realm.made(EditIntent.createCreateResource(id = child, record = node()))
            realm
                .commit(connect(MANY_FIRST, at(late, "manyFirst").itemAt("link"), child))
                .shouldBeCommitted()
            val saved = realm.resources

            realm.undo(created).conflicts().isNotEmpty() shouldBe true
            realm.resources shouldBe saved
        }
    }

    test("only the verified author of a commit undoes it, from any of their clients") {
        RealmFixture.of(catalog, seed).use { realm ->
            val other = SkirPrincipalId(kind = PrincipalId.USER, id = "other")
            val engine = SkirPrincipalId(kind = PrincipalId.SERVICE, id = "engine_one")
            val edit = realm.prepare(listOf(rename("Story")))
            val saved = realm.commit(edit, submissionOf(SubmissionKey("first-client"), realm.owner.window)).receipt().commit

            realm.undo(saved, caller = other) shouldBe UndoAuthoringCommitResponse.FORBIDDEN_ERROR
            realm.undo(saved, caller = engine) shouldBe UndoAuthoringCommitResponse.FORBIDDEN_ERROR
            // Naming the author as the initiator claims nothing the principal does not prove.
            val claimed = submissionOf(SubmissionKey("claimed"), realm.owner.window).copy(initiatedBy = AUTHOR)
            realm.undo(saved, claimed, engine) shouldBe UndoAuthoringCommitResponse.FORBIDDEN_ERROR
            realm.resources.getValue(quest).text("name") shouldBe "Story"

            realm.undo(saved, submissionOf(SubmissionKey("second-client"), realm.owner.window)).undoReceipt()
            realm.resources shouldBe seed
        }
    }

    test("one service undoes the commit of a player only for that player") {
        RealmFixture.of(catalog, seed).use { realm ->
            val engine = SkirPrincipalId(kind = PrincipalId.SERVICE, id = "engine_one")
            val otherEngine = SkirPrincipalId(kind = PrincipalId.SERVICE, id = "engine_two")
            val (first, second) = listOf("first", "second").map { SkirPrincipalId(kind = PrincipalId.MINECRAFT, id = it) }

            fun by(
                player: SkirPrincipalId?,
                key: String,
            ) = submissionOf(SubmissionKey(key), realm.owner.window).copy(initiatedBy = player)
            val saved = realm.commit(realm.prepare(listOf(rename("Story"))), by(first, "save"), engine).receipt().commit

            realm.undo(saved, by(second, "second"), engine) shouldBe UndoAuthoringCommitResponse.FORBIDDEN_ERROR
            realm.undo(saved, by(null, "nobody"), engine) shouldBe UndoAuthoringCommitResponse.FORBIDDEN_ERROR
            realm.undo(saved, by(first, "elsewhere"), otherEngine) shouldBe UndoAuthoringCommitResponse.FORBIDDEN_ERROR
            realm.resources.getValue(quest).text("name") shouldBe "Story"

            realm.undo(saved, by(first, "undo"), engine).undoReceipt()
            realm.resources shouldBe seed
        }
    }

    test("a resent undo answers with the commit it made, and one of a forgotten commit says so") {
        RealmFixture.of(catalog, seed).use { realm ->
            val renamed = realm.made(rename("Story"))
            val submission = submissionOf(SubmissionKey("undo"), realm.owner.window)
            val undone = realm.undo(renamed, submission).undoReceipt().commit
            realm.made(rename("Tale"))

            realm.undo(renamed, submission).undoReceipt().commit shouldBe undone
            realm.resources.getValue(quest).text("name") shouldBe "Tale"
            realm.undo(AuthoringCommitId(value = "forgotten")) shouldBe UndoAuthoringCommitResponse.HISTORY_UNAVAILABLE_ERROR
        }
    }
}

private fun ValueLocation.itemAt(id: String): ValueLocation = item(ItemId(value = id))
