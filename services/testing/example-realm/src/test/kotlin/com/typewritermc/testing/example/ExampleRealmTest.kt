package com.typewritermc.testing.example

import com.typewritermc.authoring.chosen
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.pages.DefinitionDefinition
import com.typewritermc.engine.pages.SequencePageDefinition
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.extensions.basic.events.PlayerJoin
import com.typewritermc.extensions.basic.events.PlayerJoinDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.setup.setup
import com.typewritermc.types.named
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.coroutines.runBlocking
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.publication.PublicationView
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import java.io.File
import java.nio.file.Path

// A test scope ends each test after a minute, and the first one here also writes what the others read, which takes a
// slow machine longer.
val ExampleRealmTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    fun artifacts(name: String) = System.getProperty("typewriter.example.$name").split(File.pathSeparator).map(Path::of)
    val shipped = exampleCatalog(artifacts("artifacts"))

    // Written once: the tests only read what the Realm saved.
    val example = testFixture { savedContent(shipped, exampleContent) }
    val values = testFixture { everyValue(shipped) }

    test("the example content is written without a problem and only uses published types") {
        runBlocking {
            val saved = example()

            saved.catalog.types.map { it.definition.id } shouldContainAll
                saved.state.resources.map { it.content.configuration.definition }
        }
    }

    // What the panel's tests are built from: another byte would build and run them all again.
    test("the same content is written as the same bytes each time") {
        runBlocking {
            val again = savedContent(shipped, exampleContent)
            AuthoringState.serializer.toBytes(again.state) shouldBe AuthoringState.serializer.toBytes(example().state)

            val (first, second) = List(2) { troubledRealm(shipped) }
            AuthoringState.serializer.toBytes(second.state) shouldBe AuthoringState.serializer.toBytes(first.state)
            PublicationView.serializer.toBytes(second.review) shouldBe PublicationView.serializer.toBytes(first.review)
        }
    }

    // The panel shows several of them together, where a shared id would put one section in the place of another.
    test("no two example realms name a resource the same") {
        val ids = listOf(example(), values()).map { saved -> saved.state.resources.map { it.id } }

        ids[0].intersect(ids[1].toSet()).shouldBeEmpty()
    }

    test("every type a creator can make has an example") {
        example().withoutExample().shouldBeEmpty()
    }

    test("every type the conformance extension adds has an example") {
        runBlocking {
            savedContent(exampleCatalog(artifacts("artifacts") + artifacts("conformance")), conformanceContent)
                .withoutExample()
                .filter { it.startsWith("Synthetic") }
                .shouldBeEmpty()
        }
    }

    test("every value a creator can hold has an example") {
        runBlocking {
            val saved = values()
            val held =
                saved.state.resources
                    .map { it.content.configuration }
                    .filter { it.definition == DefinitionDefinition.id }
                    .mapNotNull { it.chosen(0)?.named?.definition }

            saved.catalog.valueTypes
                .filter { it.definition.id !in held }
                .map { it.display.name }
                .shouldBeEmpty()
        }
    }

    test("every part of the catalog comes from the module that declares it, not from the engine it arrives in") {
        runBlocking {
            val published = savedContent(shipped, exampleContent).catalog
            val declared = catalogSources(artifacts("artifacts"), shipped, published)
            val sourceOf = published.types.zip(declared.types) { type, source -> type.definition.id to declared.sources[source] }.toMap()

            sourceOf[BookDefinition.id] shouldBe CatalogSource("typewritermc:realm", SourceKind.REALM)
            sourceOf[SequencePageDefinition.id] shouldBe CatalogSource("com.typewritermc:engine-core", SourceKind.ENGINE)
            sourceOf[PlayerJoinDefinition.id] shouldBe CatalogSource("typewritermc:basic", SourceKind.EXTENSION)
            val layout = published.presentations.indexOfFirst { it.owner.localIdentity.contains("SequencePageEditor") }
            declared.sources[declared.presentations[layout]] shouldBe CatalogSource("com.typewritermc:engine-core", SourceKind.ENGINE)
        }
    }

    test("content with a problem is refused by the place it is in") {
        runBlocking {
            val broken =
                setup("broken") {
                    library {
                        books.book("story") {
                            title("Story")
                            pages.sequencePage("start") {
                                name("Start")
                                elements.eventEntry<PlayerJoin>("joined", PlayerJoinDefinition.id.use()) {
                                    name("joined")
                                    condition(Var.Computed(Formula("event.nothing")))
                                }
                            }
                        }
                    }
                }

            shouldThrow<IllegalStateException> { savedContent(shipped, broken) }.message shouldContain "joined"
        }
    }
}

/** The types a creator can make a resource of that no saved resource is made of. */
private fun SavedContent.withoutExample(): List<String> {
    val made = state.resources.map { it.content.configuration.definition }.toSet()
    return catalog.types
        .filter { type ->
            val shape = type.definition.representation as? RepresentationTemplate.RecordWrapper
            type.searchKey != null && shape?.value?.form == RecordForm.CONCRETE && type.definition.id !in made
        }.map { it.display.name }
}
