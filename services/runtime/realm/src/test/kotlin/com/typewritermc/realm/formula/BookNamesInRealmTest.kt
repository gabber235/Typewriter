package com.typewritermc.realm.formula

import com.typewritermc.formula.TextSpan
import com.typewritermc.library.BookImport
import com.typewritermc.library.Imports
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.commit
import com.typewritermc.realm.testing.delete
import com.typewritermc.realm.testing.displayOf
import com.typewritermc.realm.testing.entryRef
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.formulaLibrary
import com.typewritermc.realm.testing.hookCatalog
import com.typewritermc.realm.testing.imports
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.referenceTargets
import com.typewritermc.realm.testing.references
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.retitle
import com.typewritermc.realm.testing.setFormula
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.storedSource
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.types.Ref
import com.typewritermc.types.toResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.kernel.v1.resource_id.ResourceId

/** Names written behind the book that brings them in, as the realm saves and shows them. */
val BookNamesInRealmTest by testSuite {
    val library =
        setup("book-names") {
            formulaLibrary {
                book("main") {
                    page("first") {
                        formula("user", entryRef, "shared")
                        formula("early", entryRef, "guild.stranger")
                        formula("early_type", ScalarKind.BOOLEAN.use, "1 is guild.Reward")
                    }
                }
                book("other") {
                    page("elsewhere") {
                        smith("stranger")
                        customType("Reward") { field("gold", intUse) }
                        smith("shared", key = "other_shared")
                    }
                }
                book("third") { page("far") { smith("shared", key = "third_shared") } }
            }
        }
    val catalog = hookCatalog()

    test("a name two imported books have is an error until the book is written in front of it") {
        withSetup(library, catalog = catalog) { lib ->
            commit(retitle(lib.named("other"), "other"), retitle(lib.named("third"), "third")).shouldBeCommitted()
            commit(importing(lib.named("main"), lib.named("other") to "", lib.named("third") to "")).shouldBeCommitted()
            errorCodesOn(lib.named("user")) shouldBe listOf("formula_ambiguous_name")

            commit(setFormula(lib.named("user"), "third.shared")).shouldBeCommitted()
            references(lib.named("user")) shouldBe listOf(TextSpan(0, 12) to lib.named("third_shared"))
            errorCodesOn(lib.named("user")).shouldBeEmpty()
        }
    }

    test("a new title, short name or name shows in the text, which is not written again") {
        withSetup(library, catalog = catalog) { lib ->
            commit(retitle(lib.named("third"), "third")).shouldBeCommitted()
            commit(importing(lib.named("main"), lib.named("third") to "")).shouldBeCommitted()
            commit(setFormula(lib.named("user"), "third.shared")).shouldBeCommitted()

            commit(retitle(lib.named("third"), "Dragon Quest")).shouldBeCommitted()
            displayOf(lib.named("user")) shouldBe "`Dragon Quest`.shared"
            commit(rename(lib.named("third_shared"), "the smith")).shouldBeCommitted()
            displayOf(lib.named("user")) shouldBe "`Dragon Quest`.`the smith`"
            commit(importing(lib.named("main"), lib.named("third") to "dragon")).shouldBeCommitted()
            displayOf(lib.named("user")) shouldBe "dragon.`the smith`"

            storedSource(lib.named("user")) shouldBe "third.shared"
            referenceTargets(lib.named("user")) shouldBe listOf(lib.named("third_shared"))
        }
    }

    test("a short name takes the place of the title, and a book on two lines goes by both") {
        withSetup(library, catalog = catalog) { lib ->
            val (main, other, user) = listOf("main", "other", "user").map(lib::named)
            commit(retitle(other, "other")).shouldBeCommitted()
            commit(importing(main, other to "one", other to "two")).shouldBeCommitted()

            listOf("one.shared", "two.shared", "shared").forEach { source ->
                commit(setFormula(user, source)).shouldBeCommitted()
                referenceTargets(user) shouldBe listOf(lib.named("other_shared"))
            }
            commit(setFormula(user, "other.shared")).shouldBeCommitted()
            errorCodesOn(user) shouldBe listOf("formula_unknown_name")
        }
    }

    test("a formula written before its book is imported binds by itself with the import") {
        withSetup(library, catalog = catalog) { lib ->
            errorCodesOn(lib.named("early")) shouldBe listOf("formula_unknown_name")

            commit(importing(lib.named("main"), lib.named("other") to "guild")).shouldBeCommitted()
            referenceTargets(lib.named("early")) shouldBe listOf(lib.named("stranger"))
            errorCodesOn(lib.named("early")).shouldBeEmpty()
        }
    }

    test("a type written before its book is imported binds by itself with the import") {
        withSetup(library, catalog = catalog) { lib ->
            errorCodesOn(lib.named("early_type")) shouldBe listOf("formula_unknown_extension")

            commit(importing(lib.named("main"), lib.named("other") to "guild")).shouldBeCommitted()
            referenceTargets(lib.named("early_type")) shouldBe listOf(lib.named("Reward"))
        }
    }

    test("a deleted name behind its book takes a new one of that book, and no other") {
        withSetup(library, catalog = catalog) { lib ->
            val early = lib.named("early")
            commit(importing(lib.named("main"), lib.named("other") to "guild", lib.named("third") to "")).shouldBeCommitted()
            commit(delete(lib.named("stranger"))).shouldBeCommitted()
            references(early) shouldBe listOf(TextSpan(0, 14) to null)

            commit(rename(lib.named("third_shared"), "stranger")).shouldBeCommitted()
            references(early) shouldBe listOf(TextSpan(0, 14) to null)
            commit(rename(lib.named("other_shared"), "stranger")).shouldBeCommitted()
            references(early) shouldBe listOf(TextSpan(0, 14) to lib.named("other_shared"))
        }
    }
}

/** The edit that makes [importer] import exactly [books], each under the short name beside it. */
private fun RealmFixture.importing(
    importer: ResourceId,
    vararg books: Pair<ResourceId, String>,
) = imports(importer, Imports(books = books.map { (book, short) -> BookImport(Ref(book.toResourceId()), short) }))
