package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.formula.Var
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.commit
import com.typewritermc.realm.testing.displayOf
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.formulas
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

/** An entry needs a name only when its name is the one way to use it. */
val NamelessEntriesTest by testSuite {
    val page =
        setup("nameless") {
            formulaPage {
                stock("apples", stock = Var.Value(3))
                variable("coins")
                definition("reward", intUse, 5)
                formula("double", intUse, "apples * 2")
            }
        }

    test("an entry is fine without a name") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            commit(rename(demo.named("apples"), "")).shouldBeCommitted()
            settle()

            errorsOn(demo.named("apples")).shouldBeEmpty()
        }
    }

    test("a variable and a definition are read by their name, so each is wrong without one, at the name") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            for (name in listOf("coins", "reward")) {
                val entry = demo.named(name)
                for (without in listOf("", "  ")) {
                    commit(rename(entry, without)).shouldBeCommitted()
                    settle()

                    val problems = errorsOn(entry)
                    problems.map { it.message } shouldContainExactly listOf("Must not be blank")
                    problems.single().primary shouldBe ValueLocation.of(entry, ValuePath.root.field("name"))
                }
            }
        }
    }

    test("a formula that already uses an entry keeps working and keeps its text when the name is taken away") {
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            commit(rename(demo.named("apples"), "")).shouldBeCommitted()
            settle()

            displayOf(demo.named("double")) shouldBe "apples * 2"
            errorsOn(demo.named("double")).shouldBeEmpty()
            formulas.value(demo.named("double")) shouldBe 6
        }
    }
}
