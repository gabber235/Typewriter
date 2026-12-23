package com.typewritermc.realm.edit

import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.commitDefinition
import com.typewritermc.realm.testing.commitRecordUser
import com.typewritermc.realm.testing.commitTypeDefinition
import com.typewritermc.realm.testing.computedVar
import com.typewritermc.realm.testing.conflicts
import com.typewritermc.realm.testing.declares
import com.typewritermc.realm.testing.delete
import com.typewritermc.realm.testing.demoOneDefinitions
import com.typewritermc.realm.testing.fieldKey
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.formulas
import com.typewritermc.realm.testing.hookCatalog
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.made
import com.typewritermc.realm.testing.plain
import com.typewritermc.realm.testing.plainType
import com.typewritermc.realm.testing.references
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.setTypes
import com.typewritermc.realm.testing.setVar
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.staticPage
import com.typewritermc.realm.testing.storedSource
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.undoReceipt
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.types.integer
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.authoring.UndoAuthoringCommitResponse
import skirout.editor.v1.authoring.UndoObstacle
import skirout.editor.v1.type_catalog.DataValue

/** An undo against what later work reads through a declaration or a name, which no link and no written value shows. */
val UndoReliedContentTest by testSuite {
    val gold = declares { record { field("gold", intUse) } }
    val purse =
        declares {
            record {
                field("gold", intUse)
                field("silver", intUse)
            }
        }
    val smithy =
        setup("undo-formulas") {
            formulaPage {
                smith()
                demoOneDefinitions()
            }
        }

    test("undoing the creation of a custom type refuses while a later value uses it, naming that value's resource") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val reward = commitTypeDefinition("Reward", gold).created()
            val created = history().first().id
            val user = commitDefinition("first", plainType(fieldKey(reward))).created()
            val used = history().first().id
            val saved = resources

            val conflicts = undo(created).conflicts()

            conflicts.map { it.obstacle }.toSet() shouldBe setOf(UndoObstacle.RELIED_ON)
            conflicts.map { it.at.resource }.toSet() shouldBe setOf(user)
            resources shouldBe saved

            undo(used).undoReceipt()
            undo(created).undoReceipt()
            (reward in resources) shouldBe false
        }
    }

    test("undoing a declaration change refuses while a later value needs what it added, elsewhere or beside it") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val reward = commitTypeDefinition("Reward", gold).created()
            val widened = made(setTypes(reward, purse))
            val user = commitRecordUser("rich", reward, "gold" to DataValue.integer(1), "silver" to DataValue.integer(2))
            val saved = resources

            undo(widened).conflicts().map { it.at.resource to it.obstacle }.toSet() shouldBe setOf(user to UndoObstacle.RELIED_ON)

            resources shouldBe saved
        }
    }

    test("undoing a declaration change keeps later work that does not need it, and ignores content that was broken before") {
        withSetup(staticPage, catalog = routeFixtureCatalog) {
            val gone = commitTypeDefinition("Gone", gold).created()
            val broken = commitDefinition("broken", plainType(fieldKey(gone))).created()
            commit(delete(gone)).shouldBeCommitted()
            val reward = commitTypeDefinition("Reward", gold).created()
            val before = resources.getValue(reward)
            val widened = made(setTypes(reward, purse))
            val other = commitDefinition("other", plainType(intUse)).created()

            undo(widened).undoReceipt()

            resources.getValue(reward) shouldBe before
            (other in resources && broken in resources) shouldBe true
        }
    }

    test("undoing the edit of a formula brings back what it read by identity, after a rename and with its old name taken") {
        withSetup(smithy, catalog = hookCatalog()) { page ->
            val reader = commitDefinition("reader", plainType(textUse)) { computedVar(it.use, "smith.name") }.created()
            val bound = references(reader)
            bound.map { it.second } shouldBe listOf(page.smith)
            val saved = resources.getValue(reader)
            val replaced = made(setVar(reader, textUse, plain("nobody")))
            commit(rename(page.smith, "blacksmith")).shouldBeCommitted()
            commit(rename(page.baseReward, "smith")).shouldBeCommitted()

            val undone = undo(replaced).undoReceipt().commit

            resources.getValue(reader) shouldBe saved
            references(reader) shouldBe bound
            formulas.value(reader) shouldBe "blacksmith"

            val redone = undo(undone).undoReceipt().commit
            undo(redone).undoReceipt()
            references(reader) shouldBe bound
            formulas.value(reader) shouldBe "blacksmith"
        }
    }

    test("undoing the edit of a formula refuses once what it read is deleted, and changes nothing") {
        withSetup(smithy, catalog = hookCatalog()) { page ->
            val reader = commitDefinition("reader", plainType(textUse)) { computedVar(it.use, "smith.name") }.created()
            val replaced = made(setVar(reader, textUse, plain("nobody")))
            commit(delete(page.smith)).shouldBeCommitted()
            val saved = resources

            undo(replaced).shouldBeInstanceOf<UndoAuthoringCommitResponse.RejectedErrorWrapper>().value.map { it.code } shouldBe
                listOf("target_resource_missing")

            resources shouldBe saved
        }
    }

    test("undoing a deletion brings back each reference it emptied, and undoing that empties them as they were") {
        withSetup(smithy, catalog = hookCatalog()) { page ->
            val before = resources
            commit(rename(page.baseReward, "starting_reward")).shouldBeCommitted()
            val renamed = resources
            val deleted = made(delete(page.baseReward))
            val emptied = resources
            storedSource(page.total) shouldBe "starting_reward + bonus(10)"

            val undone = undo(deleted).undoReceipt().commit

            resources shouldBe renamed
            resources.getValue(page.total) shouldBe before.getValue(page.total)

            undo(undone).undoReceipt()
            resources shouldBe emptied
        }
    }
}
