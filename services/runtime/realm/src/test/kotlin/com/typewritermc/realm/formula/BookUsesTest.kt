package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.configurations.ConfigurationSetDefinition
import com.typewritermc.configurations.configured
import com.typewritermc.engine.pages.StaticPageDefinition
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.library.BookImport
import com.typewritermc.library.Imports
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.collection.readLinkTargets
import com.typewritermc.realm.routes.drops
import com.typewritermc.realm.routes.move
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.commit
import com.typewritermc.realm.testing.commitBoard
import com.typewritermc.realm.testing.commitPin
import com.typewritermc.realm.testing.entryRef
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.fieldKey
import com.typewritermc.realm.testing.formulaLibrary
import com.typewritermc.realm.testing.hookCatalog
import com.typewritermc.realm.testing.imports
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.plainType
import com.typewritermc.realm.testing.retitle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureStaticEntryDefinition
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.collection.LinkTargetCollection
import skirout.editor.v1.resource_operations.ConfigurationChange
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** What a creator reads, and is offered, for something of a book that is not imported. */
val BookUsesTest by testSuite {
    val library =
        setup("book-uses") {
            formulaLibrary {
                book("shop") {
                    page("counter") {
                        smith("seller")
                        customType("Reward") { field("gold", intUse) }
                    }
                }
                book("main") {
                    page("first") {
                        smith("own")
                        bound("named", entryRef, "seller", mapOf("seller" to named("seller")))
                        definition("linked", entryRef, Ref<Nothing, Nothing>(named("seller").toResourceId()))
                        definition("typed", plainType(fieldKey(named("Reward")))) { DataValue.UNFILLED }
                        bound("inside", entryRef, "own", mapOf("own" to named("own")))
                    }
                }
            }
        }
    val catalog = hookCatalog()
    val unimported = "book_not_imported"

    test("a name, a link and a type of a book are errors until that book is imported, and again once it is not") {
        withSetup(library, catalog = catalog) { lib ->
            val uses = listOf("named", "linked", "typed").map(lib::named)

            uses.forEach { errorCodesOn(it) shouldContain unimported }
            commit(importing(lib.named("main"), lib.named("shop"))).shouldBeCommitted()
            uses.forEach { errorCodesOn(it) shouldNotContain unimported }
            commit(importing(lib.named("main"))).shouldBeCommitted()
            uses.forEach { errorCodesOn(it) shouldContain unimported }
        }
    }

    test("the error names the book and points at the imports to change") {
        withSetup(library, catalog = catalog) { lib ->
            commit(retitle(lib.named("shop"), "The Shop")).shouldBeCommitted()
            errorCodesOn(lib.named("named"))

            val error = errorsOn(lib.named("named")).single { it.code == unimported }
            error.message shouldContain "\"The Shop\""
            error.primary shouldBe ValueLocation.of(lib.named("named")).field("value").field("formula")
            error.related shouldBe listOf(ValueLocation.of(lib.named("main")).field("imports"))
        }
    }

    test("a book uses its own content, its pages and the books in its list without an import") {
        withSetup(library, catalog = catalog) { lib ->
            commit(importing(lib.named("main"), lib.named("shop"))).shouldBeCommitted()

            listOf("inside", "main", "first", "shop", "counter").forEach { errorCodesOn(lib.named(it)) shouldNotContain unimported }
        }
    }

    test("a link is offered what is in its own book and in the imported ones") {
        withSetup(library, catalog = catalog) { lib ->
            fun offered() =
                views.capture().use { lease ->
                    val link = LinkTargetCollection(link = linkOf(lib.named("linked")), collection = null)
                    lease.root
                        .readLinkTargets(link, search = "", from = 0, limit = 50)
                        .targets
                        .toSet()
                }

            offered() shouldBe setOf(lib.named("own"))
            commit(importing(lib.named("main"), lib.named("shop"))).shouldBeCommitted()
            offered() shouldBe setOf(lib.named("own"), lib.named("seller"))
        }
    }

    test("an entry moved to another book needs an import for its link, and for linking it again") {
        fun shelf(name: String) = setup(name) { library { books.book(name) { handle to pages.staticPage("page") { handle } } } }
        withSetup(shelf("boards"), catalog = catalog) { (boards, _) ->
            val board = commitBoard("board").created()
            val pin = commitPin("pin", board).created()
            val (pins, page) = withSetup(shelf("pins"))

            fun offered() = drops(pin)["LinkWith"]?.destinations.orEmpty()

            errorCodesOn(pin) shouldNotContain unimported
            move(SetupHandle<Resource>(pin.toResourceId()), page)
            errorCodesOn(pin) shouldContain unimported
            commit(EditIntent.UnsetFieldWrapper(ValueLocation.of(pin).field("board"))).shouldBeCommitted()
            offered() shouldNotContain board
            commit(importing(pins.id.toSkir(), boards.id.toSkir())).shouldBeCommitted()
            offered() shouldContain board
        }
    }

    test("what overrides a style of a book is part of that book") {
        val styled = catalog.copy(uses = mapOf("pages" to FixtureStaticEntryDefinition.configured(StaticPageDefinition)))
        withSetup(library, catalog = styled) { lib ->
            val priority = ValuePath.root.field("priority")
            operate(listOf(lib.named("main"))) {
                configure(StaticPageDefinition.appliedRecord, priority, ConfigurationChange.SetWrapper(DataValue.IntegerWrapper("3")))
            }.shouldBeCommitted()
            val override = singleOf(ConfigurationSetDefinition.id)
            val at = ValueLocation.of(override).field("values")

            errorCodesOn(override) shouldNotContain unimported
            readNow(NameAt(at, "own")) shouldBe listOf(lib.named("own"))
            readNow(NameAt(at, "seller")) shouldBe emptyList()
            commit(importing(lib.named("main"), lib.named("shop"))).shouldBeCommitted()
            readNow(NameAt(at, "seller")) shouldBe listOf(lib.named("seller"))
        }
    }
}

/** Where the plain value of the Definition [resource] holds its link. */
private fun linkOf(resource: ResourceId): ValueLocation = ValueLocation.of(resource).field("value").field("value")

/** The edit that makes [importer] import exactly [books]. */
private fun RealmFixture.importing(
    importer: ResourceId,
    vararg books: ResourceId,
) = imports(importer, Imports(books = books.map { BookImport(Ref(it.toResourceId())) }))
