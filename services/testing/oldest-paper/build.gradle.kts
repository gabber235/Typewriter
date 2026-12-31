import xyz.jpenilla.runpaper.task.RunServer
import java.net.InetAddress
import java.net.ServerSocket
import java.time.Duration

// Checks Typewriter on the oldest Paper it supports: `cargo xtask e2e oldest-paper` deploys this test only extension to its
// stack's Realm and runs that Paper, whose engine then checks itself and stops the server. No Minecraft client takes part,
// since the harness's client only joins the newest release. The module is in the build only with
// `-Ptypewriter.oldestPaper=true`, so no other build, check or pull request spends time on it.
plugins {
    id("com.typewritermc.basic-conventions")
    id("com.typewritermc.imprint")
    id("xyz.jpenilla.run-paper")
}

typewriter {
    extension {
        id = "typewritermc:oldest-paper"
        version = "1.0.0"

        sourceSet("capabilityMinecraft") {
            capabilities {
                capability(project(":engine-minecraft"), version = "^1")
            }
        }
        sourceSet("enginePaper") {
            engine(project(":engine-paper"), version = "^1")
            includes("capabilityMinecraft")
        }
    }
}

val loaderPlugin =
    configurations.create("loaderPlugin") {
        isTransitive = false
    }

dependencies {
    imprintExtensionApi(project(":typewriter-api"))
    imprintEngineCore(project(":engine-core"))
    // The engine is compiled against the newest API, so this part is too; the server brings the one it runs with.
    "enginePaperCompileOnly"(libs.paper.api)
    loaderPlugin(project(":loader-distribution"))
}

repositories { maven("https://repo.papermc.io/repository/maven-public/") }
configurations.named("enginePaperCompileClasspath") {
    attributes.attribute(TargetJvmVersion.TARGET_JVM_VERSION_ATTRIBUTE, 25)
}

runPaper { disablePluginJarDetection() }

val serverFolder = layout.buildDirectory.dir("server")

tasks.register<RunServer>("runOldestPaper") {
    dependsOn(tasks.check)
    group = "verification"
    description = "Runs the oldest supported Paper against the stack around it until Typewriter checked itself there."
    minecraftVersion(
        libs.versions.oldest.minecraft
            .get(),
    )
    build(
        libs.versions.oldest.paper.build
            .get()
            .toInt(),
    )
    // The oldest Java the services support, as an owner of such a server may run.
    javaLauncher.set(javaToolchains.launcherFor { languageVersion.set(JavaLanguageVersion.of(21)) })
    maxHeapSize = "1g"
    runDirectory.set(serverFolder)
    pluginJars.from(loaderPlugin)
    outputs.upToDateWhen { false }
    // A plugin the server refuses never stops the server.
    timeout.set(Duration.ofMinutes(10))

    val engine = providers.environmentVariable("STACK_GAME_ENGINE")
    val report = providers.gradleProperty("oldestPaper.report")
    val log = providers.gradleProperty("oldestPaper.log")
    val server = serverFolder
    doFirst {
        val folder = server.get().asFile
        check(folder.deleteRecursively()) { "Cannot clear $folder" }
        folder.mkdirs()
        folder.resolve("eula.txt").writeText("eula=true\n")
        val loopback = InetAddress.getLoopbackAddress()
        val port = ServerSocket(0, 1, loopback).use { it.localPort }
        folder.resolve("server.properties").writeText(
            """
            server-ip=${loopback.hostAddress}
            server-port=$port
            online-mode=false
            level-type=minecraft\:flat
            generator-settings={"layers":[{"block":"minecraft:bedrock","height":1}],"biome":"minecraft:the_void"}
            allow-nether=false
            """.trimIndent(),
        )
        environment("TYPEWRITER_REGISTRATION_TOKEN_FILE", "${engine.get()}/registration-token")
        environment("TYPEWRITER_OLDEST_PAPER_ACTIVE", "${engine.get()}/active")
        environment("TYPEWRITER_OLDEST_PAPER_REPORT", report.get())
        val output = File(log.get()).outputStream()
        standardOutput = output
        errorOutput = output
    }
}
