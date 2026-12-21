package com.typewritermc.realm

import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.formula.Var
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.LibraryDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.tag
import com.typewritermc.library.taxonomy
import com.typewritermc.library.title
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.RealmStorage
import com.typewritermc.realm.testing.declares
import com.typewritermc.realm.testing.definitionOf
import com.typewritermc.realm.testing.fieldKey
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.link
import com.typewritermc.realm.testing.links
import com.typewritermc.realm.testing.plain
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.recordDefinition
import com.typewritermc.realm.testing.resolvedSchema
import com.typewritermc.realm.testing.text
import com.typewritermc.realm.testing.typeUse
import com.typewritermc.realm.testing.value
import com.typewritermc.realm.testing.varValue
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.fixtureTimelinePage
import com.typewritermc.testing.routes.name
import com.typewritermc.testkit.setup.SetupRejected
import com.typewritermc.types.Type
import com.typewritermc.types.catalog.content
import com.typewritermc.types.integer
import com.typewritermc.types.items
import com.typewritermc.types.record
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.string.shouldStartWith
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.typed_value.PortableValue

val SetupApplierTest by testSuite {
    val greeting =
        setup("greeting") {
            library {
                books.book("greeting") {
                    title("Greeting")
                    pages.fixtureTimelinePage("start") { name("Start") }
                    pages.fixtureTimelinePage("end") { name("End") }
                    handle
                }
            }
        }

    test("a setup's resources are saved under their owners in builder order") {
        withSetup(greeting, RealmStorage.Surreal, routeFixtureCatalog) { book ->
            restart()

            val saved = resources.getValue(book.id.toSkir())
            saved.links("pages").map { resources.getValue(it).text("name") } shouldBe listOf("Start", "End")
            saved.link("library") shouldBe resources.filterValues { it.configuration.definition == LibraryDefinition.id }.keys.single()
        }
    }

    test("a refused setup names the setup path of the problem and saves nothing") {
        val quest = setup("quest") { taxonomy { tags.tag("quest") { name("Quest") } } }

        RealmFixture.core().use { realm ->
            realm.withSetup(quest)
            val before = realm.resources

            val error = shouldThrow<SetupRejected> { realm.withSetup(quest) }

            error.problems.single() shouldStartWith "taxonomy / tags quest"
            error.problems.single() shouldContain "resource_already_exists"
            realm.resources shouldBe before
        }
    }

    test("a removed setup leaves none of its resources, and the realm as it was before") {
        RealmFixture.core(catalog = routeFixtureCatalog).use { realm ->
            val before = realm.resources
            realm.withSetup(greeting)

            realm.withoutSetup(greeting)

            realm.resources shouldBe before
        }
    }

    test("a changed setup writes the fields that differ on the parts it created, and keeps every part") {
        val titled = { title: String ->
            setup("titled") {
                library {
                    books.book("titled") {
                        this.title(title)
                        pages.fixtureTimelinePage("start") { name("Start") }
                        handle
                    }
                }
            }
        }
        RealmFixture.core(catalog = routeFixtureCatalog).use { realm ->
            val book = realm.withSetup(titled("Before"))
            val before = realm.resources

            realm.changeSetup(titled("Before"), titled("After"))

            realm.resources.keys shouldBe before.keys
            realm.resources.getValue(book.id.toSkir()).text("title") shouldBe "After"
            realm.resources.filterKeys { it != book.id.toSkir() } shouldBe before.filterKeys { it != book.id.toSkir() }
        }
    }

    val onePage =
        setup("paged") {
            library {
                books.book("paged") {
                    title("Paged")
                    pages.fixtureTimelinePage("start") { name("Start") }
                    handle
                }
            }
        }
    val twoPages =
        setup("paged") {
            library {
                books.book("paged") {
                    title("Paged")
                    pages.fixtureTimelinePage("start") { name("Start") }
                    pages.fixtureTimelinePage("end") { name("End") }
                    handle
                }
            }
        }

    test("a changed setup creates a part its changed form adds, under its owner after the parts before it") {
        RealmFixture.core(catalog = routeFixtureCatalog).use { realm ->
            val book = realm.withSetup(onePage)

            realm.changeSetup(onePage, twoPages)

            val pages = realm.resources.getValue(book.id.toSkir()).links("pages")
            pages.map { realm.resources.getValue(it).text("name") } shouldBe listOf("Start", "End")
            realm.resources.getValue(pages.last()).link("book") shouldBe book.id.toSkir()
        }
    }

    test("a changed setup deletes a part its changed form drops, and leaves the realm as the smaller form made it") {
        RealmFixture.core(catalog = routeFixtureCatalog).use { realm ->
            realm.withSetup(onePage)
            val smaller = realm.resources
            realm.withoutSetup(onePage)
            realm.withSetup(twoPages)

            realm.changeSetup(twoPages, onePage)

            val book = realm.resources.values.single { it.configuration.definition == BookDefinition.id }
            book.links("pages").map { realm.resources.getValue(it).text("name") } shouldBe listOf("Start")
            realm.resources.keys shouldBe smaller.keys
            realm.resources.values.map { it.configuration } shouldBe smaller.values.map { it.configuration }
        }
    }

    test("two setups that share a part create it once") {
        withSetup(greeting + greeting, catalog = routeFixtureCatalog) { _ ->
            resources.values.count { it.configuration.definition == BookDefinition.id } shouldBe 1
        }
    }

    test("a generic resource is saved as the application its setup names, with its values") {
        val reward =
            setup("reward") {
                library {
                    books.book("rewards") {
                        pages.staticPage("rewards") { elements.definition<Int>("base_reward", intUse) { value(Var.Value(50)) } }
                    }
                }
            }

        withSetup(reward, catalog = routeFixtureCatalog) { baseReward ->
            record(baseReward.id.toSkir()).configuration shouldBe TypeSelection.of(definitionOf(intUse))
            varValue(baseReward.id.toSkir()) shouldBe plain(50)
        }
    }

    test("a setup seeds the types a resource declares") {
        val custom =
            setup("custom-type") {
                library {
                    books.book("types") {
                        pages.staticPage("types") {
                            elements.definition<Type>("Reward", typeUse) {
                                val reward = TypeDefinitionId.content(handle.id.toSkir(), "reward")
                                types = listOf(recordDefinition(reward))
                                value(Var.Value(Type(reward.use())))
                            }
                        }
                    }
                }
            }

        withSetup(custom, catalog = routeFixtureCatalog) { reward ->
            val id = reward.id.toSkir()
            record(id).types shouldBe listOf(recordDefinition(TypeDefinitionId.content(id, "reward")))
            resolvedSchema(fieldKey(id))
        }
    }

    test("a setup seeds an inline record value with no Kotlin class") {
        val gift =
            setup("inline-gift") {
                library {
                    books.book("gifts") {
                        pages.staticPage("gifts") {
                            val declared = declares { record("k1") { field("gold", intUse) } }.on(elements.idOf("gift").toSkir())
                            elements.definition<PortableValue>("gift", declared.use) {
                                types = declared.types
                                value(
                                    Var.Value(
                                        PortableValue(
                                            actualType = declared.use,
                                            payload =
                                                DataValue.record("gold" to DataValue.integer(5)),
                                        ),
                                    ),
                                )
                            }
                        }
                    }
                }
            }

        withSetup(gift, catalog = routeFixtureCatalog) { handle ->
            value(handle.id.toSkir(), "value", "value", "gold") shouldBe DataValue.integer(5)
        }
    }
}
