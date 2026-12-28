package com.typewritermc.testing.example

import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.extensions.basic.events.PlayerJoin
import com.typewritermc.extensions.basic.events.PlayerJoinDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.setup.setup
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.matchers.string.shouldContain
import kotlinx.coroutines.runBlocking
import java.io.File
import java.nio.file.Path

val ExampleRealmTest by testSuite {
    val artifacts = System.getProperty("typewriter.example.artifacts").split(File.pathSeparator).map(Path::of)

    test("the example content is written without a problem and only uses published types") {
        runBlocking {
            val realm = exampleRealm(artifacts)

            realm.starts.shouldNotBeEmpty()
            realm.catalog.types.map { it.definition.id } shouldContainAll
                realm.state.resources.map { it.content.configuration.definition }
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

            shouldThrow<IllegalStateException> { exampleRealm(artifacts, broken) }.message shouldContain "joined"
        }
    }
}
