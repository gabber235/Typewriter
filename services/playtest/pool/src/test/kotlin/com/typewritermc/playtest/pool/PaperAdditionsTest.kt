package com.typewritermc.playtest.pool

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import java.nio.file.Files
import java.nio.file.Path
import kotlin.io.path.createDirectories
import kotlin.io.path.readText

val PaperAdditionsTest by testSuite {
    test("every module's files land in Paper's folder at their own paths, beside the framework's") {
        val paper = Files.createTempDirectory("paper").also { it.resolve("plugins").createDirectories() }
        Files.writeString(paper.resolve("plugins/playtest-plugin.jar"), "framework")
        val typewriter =
            addition(
                mapOf(
                    "plugins/typewriter.jar" to "loader",
                    "plugins/Typewriter/artifacts/inbox/manual/engine.jar" to "engine",
                ),
            )
        val sibling = addition(mapOf("plugins/Sibling/config.yml" to "a: 1"))

        PaperAdditions(listOf(typewriter, sibling)).copyInto(paper)

        paper.resolve("plugins/playtest-plugin.jar").readText() shouldBe "framework"
        paper.resolve("plugins/typewriter.jar").readText() shouldBe "loader"
        paper.resolve("plugins/Typewriter/artifacts/inbox/manual/engine.jar").readText() shouldBe "engine"
        paper.resolve("plugins/Sibling/config.yml").readText() shouldBe "a: 1"
    }

    test("two modules may add the same file when its content agrees, and fail naming both when it differs") {
        val paper = Files.createTempDirectory("paper")
        val first = addition(mapOf("plugins/typewriter.jar" to "loader"))
        val same = addition(mapOf("plugins/typewriter.jar" to "loader"))
        val other = addition(mapOf("plugins/typewriter.jar" to "another loader"))

        PaperAdditions(listOf(first, same)).copyInto(paper)
        val clash = shouldThrow<IllegalStateException> { PaperAdditions(listOf(first, other)).copyInto(Files.createTempDirectory("paper")) }

        paper.resolve("plugins/typewriter.jar").readText() shouldBe "loader"
        clash.message shouldContain "plugins/typewriter.jar"
        clash.message shouldContain first.toString()
        clash.message shouldContain other.toString()
    }

    test("Paper's environment is every module's, and two modules that set one name to different values fail naming it") {
        val typewriter = addition(env = mapOf("TYPEWRITER_CONFIG_FILE" to "/stack/paper.properties"))
        val sibling = addition(env = mapOf("SIBLING" to "1", "TYPEWRITER_CONFIG_FILE" to "/stack/paper.properties"))
        val other = addition(env = mapOf("TYPEWRITER_CONFIG_FILE" to "/elsewhere.properties"))

        PaperAdditions(listOf(typewriter, sibling)).environment() shouldBe
            mapOf("TYPEWRITER_CONFIG_FILE" to "/stack/paper.properties", "SIBLING" to "1")
        shouldThrow<IllegalStateException> { PaperAdditions(listOf(typewriter, other)).environment() }.message shouldContain
            "TYPEWRITER_CONFIG_FILE"
    }

    test("a value a module takes from the run's environment is filled in as Paper boots, and one the run does not set fails naming it") {
        val typewriter =
            addition(
                env =
                    mapOf(
                        "TYPEWRITER_CONFIG_FILE" to "\${TYPEWRITER_CONFIG_FILE}",
                        "TYPEWRITER_REGISTRATION_TOKEN_FILE" to "\${STACK_GAME_ENGINE}/registration-token",
                    ),
            )
        val stack = mapOf("TYPEWRITER_CONFIG_FILE" to "/stack/paper.properties", "STACK_GAME_ENGINE" to "/stack/engine")

        PaperAdditions(listOf(typewriter), run = stack).environment() shouldBe
            mapOf(
                "TYPEWRITER_CONFIG_FILE" to "/stack/paper.properties",
                "TYPEWRITER_REGISTRATION_TOKEN_FILE" to "/stack/engine/registration-token",
            )
        val unset =
            shouldThrow<IllegalStateException> {
                PaperAdditions(listOf(typewriter), run = mapOf("STACK_GAME_ENGINE" to "/stack/engine")).environment()
            }
        unset.message shouldContain "TYPEWRITER_CONFIG_FILE"
        unset.message shouldContain "not set"
    }

    test("what Paper awaits before players join is every module's, each file filled in from the run's environment") {
        val typewriter =
            addition(awaits = mapOf("Typewriter's engine on this Paper to be active" to "\${STACK_GAME_ENGINE}/active"))
        val sibling = addition(awaits = mapOf("the sibling's world to load" to "/sibling/world"))

        PaperAdditions(listOf(typewriter, sibling), run = mapOf("STACK_GAME_ENGINE" to "/stack/engine")).awaited() shouldBe
            mapOf(
                "Typewriter's engine on this Paper to be active" to Path.of("/stack/engine/active"),
                "the sibling's world to load" to Path.of("/sibling/world"),
            )
    }

    test("what Paper writes under a path a module links lands in the folder the run names for it, beside the module's own files") {
        val paper = Files.createTempDirectory("paper")
        val memory = Files.createTempDirectory("memory")
        val typewriter =
            addition(
                files = mapOf("plugins/Typewriter/artifacts/engine.jar" to "engine"),
                links = mapOf("plugins/Typewriter/runtime" to "\${STACK_GAME_RUNTIME}"),
            )

        PaperAdditions(listOf(typewriter), run = mapOf("STACK_GAME_RUNTIME" to "$memory/game-paper")).copyInto(paper)
        val state = paper.resolve("plugins/Typewriter/runtime/primary_engine/state").createDirectories()
        Files.writeString(state.resolve("outbox"), "waiting")

        memory.resolve("game-paper/primary_engine/state/outbox").readText() shouldBe "waiting"
        paper.resolve("plugins/Typewriter/artifacts/engine.jar").readText() shouldBe "engine"
    }

    test("a build whose modules add nothing leaves Paper's folder and environment as the framework sets them, and awaits nothing") {
        val paper = Files.createTempDirectory("paper")

        PaperAdditions(listOf(addition())).copyInto(paper)

        Files.list(paper).use { it.count() } shouldBe 0
        PaperAdditions(listOf()).environment() shouldBe mapOf()
        PaperAdditions(listOf(addition())).awaited() shouldBe mapOf()
    }
}
