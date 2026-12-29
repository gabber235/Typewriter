package com.typewritermc.playtest.pool

import java.nio.file.Files
import java.nio.file.Path
import java.util.Properties
import kotlin.io.path.createDirectories
import kotlin.io.path.exists
import kotlin.io.path.isRegularFile
import kotlin.io.path.reader
import kotlin.io.path.relativeTo

/**
 * What the build's game modules add to the Paper the pool boots: one folder per module, as its
 * `gamePaper { ... }` declares it. A folder holds [FILES], copied into Paper's folder at the same paths
 * (plugin jars under `plugins/`), [LINKS], folders from outside that are linked into it, [ENV], the
 * environment Paper starts with, and [AWAITS], the files Paper waits for before any player joins it. The
 * pool takes the union of every module's additions, as every module shares the Paper; two modules that
 * disagree on a file, a link, a variable or an awaited file fail before Paper starts.
 *
 * A value may take a variable of [run], the environment the game suite runs in, as `${NAME}`: the build
 * writes the additions whatever runs around it, and Paper's boot fills them in, so a value only the
 * running stack knows never holds back the build.
 */
internal class PaperAdditions(
    private val dirs: List<Path>,
    private val run: Map<String, String> = System.getenv(),
) {
    /** Copies every module's files into the Paper folder [paper] and links every module's folders into it. */
    fun copyInto(paper: Path) {
        files().forEach { (path, source) ->
            val target = paper.resolve(path)
            target.parent.createDirectories()
            Files.copy(source, target)
        }
        union(dirs.map { it.resolve(LINKS) }).forEach { (path, folder) ->
            val link = paper.resolve(path)
            link.parent.createDirectories()
            Files.createSymbolicLink(link, Path.of(filledIn(path, folder)).createDirectories())
        }
    }

    /**
     * Paper's environment: what every module sets, each `${NAME}` filled in from [run]. A variable [run]
     * does not set fails naming it.
     */
    fun environment(): Map<String, String> = union(dirs.map { it.resolve(ENV) }).mapValues { (name, value) -> filledIn(name, value) }

    /**
     * What Paper awaits before any player joins it: every module's files by what each means, such as the file the
     * stack writes once Typewriter's engine on this Paper is active, each `${NAME}` filled in from [run].
     */
    fun awaited(): Map<String, Path> = union(dirs.map { it.resolve(AWAITS) }).mapValues { (name, value) -> Path.of(filledIn(name, value)) }

    private fun filledIn(
        name: String,
        value: String,
    ): String =
        RUN_VARIABLE.replace(value) { reference ->
            val variable = reference.groupValues[1]
            checkNotNull(run[variable]) {
                "Paper's $name takes $variable from the environment the game suite runs in, which does not set it"
            }
        }

    /** Every name the properties [files] set; a name two files set to different values fails naming both. */
    private fun union(files: List<Path>): Map<String, String> {
        val set = mutableMapOf<String, Pair<String, Path>>()
        files.filter { it.exists() }.forEach { file ->
            val properties = Properties().apply { file.reader().use(::load) }
            properties.stringPropertyNames().forEach { name ->
                val value = properties.getProperty(name)
                val earlier = set.putIfAbsent(name, value to file)
                check(earlier == null || earlier.first == value) {
                    "Paper's $name is set to \"${earlier!!.first}\" by ${earlier.second} and to \"$value\" by $file"
                }
            }
        }
        return set.mapValues { it.value.first }
    }

    /** Every module's file by its path in Paper's folder, once each; a path two modules fill differently fails. */
    private fun files(): Map<String, Path> {
        val files = mutableMapOf<String, Path>()
        dirs.map { it.resolve(FILES) }.filter { it.exists() }.forEach { root ->
            Files.walk(root).use { walk -> walk.filter { it.isRegularFile() }.toList() }.forEach { source ->
                val path = source.relativeTo(root).joinToString("/")
                val earlier = files.putIfAbsent(path, source)
                check(earlier == null || Files.mismatch(earlier, source) == -1L) {
                    "$path goes into Paper's folder from two game modules with different content: $earlier and $source"
                }
            }
        }
        return files
    }

    companion object {
        /** The folder of an addition whose files go into Paper's folder. */
        const val FILES = "files"

        /** The properties file of an addition that names Paper's environment. */
        const val ENV = "env.properties"

        /** The properties file of an addition that names the files Paper awaits, by what each means. */
        const val AWAITS = "awaits.properties"

        /** The properties file of an addition that names the folders linked into Paper's, by their path in it. */
        const val LINKS = "links.properties"

        /** A variable of the run's environment in a value, as `gamePaper.fromRun` writes it. */
        private val RUN_VARIABLE = Regex("""\$\{([A-Za-z_][A-Za-z0-9_]*)}""")
    }
}
