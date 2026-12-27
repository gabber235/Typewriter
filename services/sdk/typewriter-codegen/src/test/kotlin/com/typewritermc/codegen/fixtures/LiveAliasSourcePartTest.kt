package com.typewritermc.codegen.fixtures

import com.tschuchort.compiletesting.SourceFile
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import org.jetbrains.kotlin.compiler.plugin.ExperimentalCompilerApi

/** Only the common part of an extension is on every Realm, so formulas could miss a mirror declared in another part. */
@OptIn(ExperimentalCompilerApi::class)
val LiveAliasSourcePartTest by testSuite {
    val source =
        listOf(
            SourceFile.kotlin(
                "Places.kt",
                """
                package fixture

                import com.typewritermc.identity.Protagonist
                import com.typewritermc.live.Mirror
                import com.typewritermc.types.TypewriterType

                @TypewriterType(id = "a0000000000000000000000000000a21")
                data class Place(val x: Double)

                typealias PlayerPlace = Mirror<Protagonist, Place>
                """.trimIndent(),
            ),
        )

    fun compiledIn(part: String) = FixtureCompiler.compile(source, FixtureCompiler.OPTIONS + ("typewriter.sourcePart" to part))

    test("an alias of a mirror in the common part declares it") {
        val compiled = compiledIn("common")
        withClue(compiled.messages) { compiled.errors.shouldBeEmpty() }
    }

    test("an alias of a mirror in a part only one engine loads is refused") {
        val compiled = compiledIn("enginePaper")
        withClue(compiled.messages) {
            compiled.errors shouldContainExactly
                listOf(
                    ReportedError(
                        "Places.kt",
                        10,
                        "Formulas know a Mirror by its alias, and a Realm can be without the enginePaper source part. " +
                            "Move PlayerPlace to the common source part.",
                    ),
                )
        }
    }
}
