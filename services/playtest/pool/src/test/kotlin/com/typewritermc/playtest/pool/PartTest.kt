package com.typewritermc.playtest.pool

import com.typewritermc.playtest.launch.PartFile
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.optional.shouldBePresent
import io.kotest.matchers.shouldBe
import java.nio.file.Files

val PartTest by testSuite {
    test("a part names its process in its folder") {
        val dir = Files.createTempDirectory("client-gv-1")
        val part = Part.launch("Client gv-1", PartCommand(listOf("sleep", "30"), dir, mapOf()), dir.resolve("client-gv-1.log"))

        try {
            PartFile.read(dir.resolve(PartFile.NAME)).flatMap(PartFile::running) shouldBePresent {
                it.pid() shouldBe part.process.pid()
            }
        } finally {
            part.process.destroyForcibly()
        }
    }
}
