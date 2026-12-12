package com.typewritermc.playtest.pool

import com.typewritermc.playtest.launch.PartLimit
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import java.nio.file.Files
import java.nio.file.Path

/** What every part the pool starts is launched with: the pool's [settings] and the [poolPort] it dials the pool on. */
internal class PartLaunch(
    val settings: PoolSettings,
    val poolPort: Int,
)

/**
 * The command line of each game part the pool starts. Each JVM's heap is capped at its kind's size
 * ([PartLimit]).
 */
internal object Launches {
    /**
     * The shared Paper in [folder]. It starts the patched server on its class path directly, as
     * Paperclip would after its patch check.
     */
    fun sharedPaper(
        launch: PartLaunch,
        folder: PaperFolder,
        server: PaperServer,
    ): List<String> {
        val (settings, poolPort) = launch.settings to launch.poolPort
        return buildList {
            add(settings.launched.java.toString())
            add(PartLimit.SHARED_PAPER.heapFlag())
            add("-javaagent:${settings.launched.agentJar}")
            add("-Dplaytest.pool.port=$poolPort")
            add("-Dplaytest.paper.name=${folder.name}")
            add("-cp")
            add(server.classPath.joinToString(File.pathSeparator))
            add(server.mainClass)
            add("--nogui")
        }
    }

    /**
     * [player]'s client in [dir], from the launch Loom wrote, its input arriving by [input].
     */
    fun client(
        launch: PartLaunch,
        player: String,
        input: InputPath,
        dir: Path,
    ): List<String> {
        val (settings, poolPort) = launch.settings to launch.poolPort
        val loom = Json.parseToJsonElement(Files.readString(settings.launched.clientLaunch)).jsonObject

        fun strings(key: String) = loom.getValue(key).jsonArray.map { it.jsonPrimitive.content }
        return buildList {
            add(settings.launched.java.toString())
            // Loom's argument files hold what the classpath below already carries.
            addAll(strings("jvmArgs").filterNot { it.startsWith("@") })
            add(PartLimit.CLIENT.heapFlag())
            add("-Dplaytest.pool.port=$poolPort")
            add("-Dplaytest.player=$player")
            add("-Dplaytest.input=${input.property}")
            add("-cp")
            add(strings("classpath").joinToString(File.pathSeparator))
            add(loom.getValue("main").jsonPrimitive.content)
            addAll(strings("args"))
            addAll(listOf("--username", player, "--offlineDeveloperMode", "--gameDir", dir.toString(), "--width", "854", "--height", "480"))
        }
    }
}
