package com.typewritermc.playtest.pool

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import java.nio.file.Files

val LaunchesTest by testSuite {
    test(
        "every game JVM the pool starts caps its heap at its share of its kind's memory limit: the shared Paper, an own Paper and a client",
    ) {
        val dir = Files.createTempDirectory("launches")
        val settings = poolSettings(dir, clients = 4)
        Files.writeString(
            settings.launched.clientLaunch,
            """{"jvmArgs": [], "classpath": ["client.jar"], "main": "net.minecraft.client.main.Main", "args": []}""",
        )
        val server = PaperServer(listOf(dir.resolve("server.jar")), "io.papermc.paper.PaperBootstrap")
        val folder = PaperFolder("paper", dir.resolve("paper"), 25565, dir.resolve("paper.log"), slot = 0)

        // 66% of 3904 MiB, 46% of 2393 MiB and 42% of 1775 MiB.
        Launches.sharedPaper(PartLaunch(settings, 4000), folder, server, "output=none") shouldContain "-Xmx2576m"
        Launches.ownPaper(PartLaunch(settings, 4000), folder, server, "output=none", listOf()) shouldContain "-Xmx1100m"
        Launches.client(PartLaunch(settings, 4000), "gv-1", InputPath.SDL, dir.resolve("client-gv-1")) shouldContain "-Xmx745m"
    }

    test("a Paper keeps the records of the work its ticks wait for beside its log, under its own name") {
        val dir = Files.createTempDirectory("launches")
        val settings = poolSettings(dir, clients = 1)
        val server = PaperServer(listOf(dir.resolve("server.jar")), "io.papermc.paper.PaperBootstrap")
        val folder = PaperFolder("paper-2", dir.resolve("paper-2"), 25565, dir.resolve("logs/paper-2.log"), slot = 1)

        Launches.ownPaper(PartLaunch(settings, 4000), folder, server, "output=none", listOf()) shouldContain
            "-Dplaytest.work.records=${dir.resolve("logs/paper-2-work.jsonl")}"
    }

    test("a client on a virtual display opens the GL and X libraries the profile names, before the ones the pool runs with") {
        val run = mapOf(GL_LIBRARY_PATH to "/mesa/lib:/libglvnd/lib", "LD_LIBRARY_PATH" to "/epoxy/lib", "PATH" to "/bin")

        Launches.clientEnvironment(InputPath.XTEST, ":7", run) shouldBe
            mapOf("DISPLAY" to ":7", "LD_LIBRARY_PATH" to "/mesa/lib:/libglvnd/lib:/epoxy/lib")
        Launches.clientEnvironment(InputPath.XTEST, ":7", run - "LD_LIBRARY_PATH") shouldBe
            mapOf("DISPLAY" to ":7", "LD_LIBRARY_PATH" to "/mesa/lib:/libglvnd/lib")
    }

    test("a client on a virtual display outside the e2e profile fails naming the profile instead of crashing in its GL setup") {
        shouldThrow<IllegalStateException> {
            Launches.clientEnvironment(InputPath.XTEST, ":7", mapOf("PATH" to "/bin"))
        }.message shouldContain "devenv --profile e2e shell"
    }

    test("a virtual display starts with no library path, so Xvfb loads only the libraries it was built against") {
        val run = mapOf(GL_LIBRARY_PATH to "/libglvnd/lib", "LD_LIBRARY_PATH" to "/libglvnd/lib", "PATH" to "/bin")

        Launches.displayEnvironment(run) shouldBe mapOf(GL_LIBRARY_PATH to "/libglvnd/lib", "PATH" to "/bin")
    }
}
