package com.typewritermc.playtest.pool

import com.typewritermc.playtest.launch.PartLimit
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import java.nio.file.Files
import java.nio.file.Path

/**
 * The variable the devenv e2e profile names the GL and X libraries in that the windows on a virtual display
 * open by name: libGL through libglvnd, Mesa, libvulkan and the X libraries. It is never `LD_LIBRARY_PATH`
 * itself, since every process of the shell would inherit it and Xvfb crashes loading libglvnd's libraries.
 */
internal const val GL_LIBRARY_PATH = "TYPEWRITER_GL_LIBRARY_PATH"

/** What every part the pool starts is launched with: the pool's [settings] and the [poolPort] it dials the pool on. */
internal class PartLaunch(
    val settings: PoolSettings,
    val poolPort: Int,
)

/**
 * The command line of each game part the pool starts. Each JVM's heap is capped at its share of its
 * kind's memory limit ([PartLimit]).
 */
internal object Launches {
    /** The shared Paper in [folder], counting coverage with the JaCoCo agent's [coverage] options. */
    fun sharedPaper(
        launch: PartLaunch,
        folder: PaperFolder,
        server: PaperServer,
        coverage: String,
    ): List<String> = paper(launch, folder, server, coverage, PartLimit.SHARED_PAPER, listOf())

    /** A restart attempt's own Paper in [folder], with [flags] before the rest. */
    fun ownPaper(
        launch: PartLaunch,
        folder: PaperFolder,
        server: PaperServer,
        coverage: String,
        flags: List<String>,
    ): List<String> = paper(launch, folder, server, coverage, PartLimit.OWN_PAPER, flags)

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

    /**
     * The environment a client adds to the pool's own [run], its input arriving by [input]. For XTest the
     * client draws on [display] and opens the profile's [GL_LIBRARY_PATH] libraries before [run]'s own.
     */
    fun clientEnvironment(
        input: InputPath,
        display: String?,
        run: Map<String, String> = System.getenv(),
    ): Map<String, String> =
        when (input) {
            // A background app on macOS: the window never takes focus from the developer.
            InputPath.SDL -> {
                mapOf("SDL_MAC_BACKGROUND_APP" to "1")
            }

            InputPath.XTEST -> {
                val gl =
                    checkNotNull(run[GL_LIBRARY_PATH]) {
                        "$GL_LIBRARY_PATH is not set: a game client on a virtual display runs under `devenv --profile e2e shell`"
                    }
                val libraries = listOfNotNull(gl, run[LIBRARY_PATH]?.takeIf(String::isNotEmpty))
                mapOf("DISPLAY" to checkNotNull(display), LIBRARY_PATH to libraries.joinToString(File.pathSeparator))
            }
        }

    /**
     * The environment a virtual display starts with: the pool's own [run] without a library path, since
     * Xvfb finds the libraries it was built against itself and crashes loading libglvnd's.
     */
    fun displayEnvironment(run: Map<String, String> = System.getenv()): Map<String, String> = run - LIBRARY_PATH

    private const val LIBRARY_PATH = "LD_LIBRARY_PATH"

    /**
     * A Paper in [folder] with its heap capped at its share of its kind's [limit]. It starts the patched server on its class
     * path directly, as Paperclip would after its patch check: Java's ahead of time cache holds only
     * classes the JVM's own loaders load, never those of Paperclip's loader.
     */
    private fun paper(
        launch: PartLaunch,
        folder: PaperFolder,
        server: PaperServer,
        coverage: String,
        limit: PartLimit,
        flags: List<String>,
    ): List<String> {
        val (settings, poolPort) = launch.settings to launch.poolPort
        return buildList {
            add(settings.launched.java.toString())
            add(limit.heapFlag())
            addAll(flags)
            add("-javaagent:${settings.launched.agentJar}")
            add("-javaagent:${settings.launched.coverageAgentJar}=$coverage")
            add("-Dplaytest.pool.port=$poolPort")
            add("-Dplaytest.paper.name=${folder.name}")
            add("-Dplaytest.work.records=${folder.workRecords}")
            add("-cp")
            add(server.classPath.joinToString(File.pathSeparator))
            add(server.mainClass)
            add("--nogui")
        }
    }
}
