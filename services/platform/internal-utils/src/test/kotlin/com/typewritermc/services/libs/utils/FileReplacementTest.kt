package com.typewritermc.services.libs.utils

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import java.nio.file.Files
import kotlin.io.path.listDirectoryEntries
import kotlin.io.path.readText

val FileReplacementTest by testSuite {
    test("writes and replaces a file, making its directory and leaving nothing beside it") {
        val file = Files.createTempDirectory("file-replacement").resolve("state").resolve("current")

        file.replaceBytes("first".toByteArray())
        file.replaceBytes("second".toByteArray())

        file.readText() shouldBe "second"
        file.parent.listDirectoryEntries() shouldContainExactly listOf(file)
    }
}
