package com.typewritermc.playtest.pool

import com.typewritermc.playtest.wire.ofRepeat
import skirout.harness.v1.test_run.AttemptPolicy
import java.nio.file.Path

/** The run the pool serves: run [id], its [file], its attempt [policy] and its [logs] folder. */
internal class ServedRun(
    /** The run that started the pool, the only one it serves. */
    val id: String,
    /** The run's file, which the pool writes as it takes up the run and after every attempt. */
    val file: Path,
    /** How the run makes the attempts of each requirement, as its file states. */
    val policy: AttemptPolicy,
    /** The run's logs folder: the pool's own log, and one for every Paper, client and display. */
    val logs: Path,
)

/**
 * What the pool launches: Paper from [paperDir] with [pluginJar] and the playtest agent [agentJar],
 * clients as [clientLaunch] describes, all on [java].
 */
internal class Launched(
    val java: Path,
    val paperDir: Path,
    val agentJar: Path,
    val pluginJar: Path,
    val clientLaunch: Path,
)

/**
 * Where the pool lives, the [run] it serves and what it [launched]. The build starts the pool with every
 * `-Dplaytest.*` property its game test tasks set.
 */
internal class PoolSettings(
    val poolDir: Path,
    val run: ServedRun,
    val launched: Launched,
    /** How many warm clients the pool keeps, each with a player of its own. */
    val clients: Int,
    /** What the build's game modules add to Paper. */
    val paperAdditions: PaperAdditions = PaperAdditions(listOf()),
) {
    /** The pool's own log, which the build appends the pool's output to. */
    val poolLog: Path get() = run.logs.resolve("pool.log")

    companion object {
        fun fromSystemProperties() =
            PoolSettings(
                poolDir = path("playtest.poolDir"),
                run =
                    ServedRun(
                        id = required("playtest.run"),
                        file = path("playtest.testRun"),
                        policy = AttemptPolicy.ofRepeat(System.getProperty("playtest.repeat")),
                        logs = path("playtest.logs"),
                    ),
                launched =
                    Launched(
                        java = path("playtest.java"),
                        paperDir = path("playtest.paper"),
                        agentJar = path("playtest.agent"),
                        pluginJar = path("playtest.plugin"),
                        clientLaunch = path("playtest.clientLaunch"),
                    ),
                clients = System.getProperty("playtest.clients", "3").toInt(),
                paperAdditions =
                    PaperAdditions(
                        System
                            .getProperty("playtest.paperAdditions", "")
                            .split(java.io.File.pathSeparator)
                            .filter(String::isNotEmpty)
                            .map(Path::of),
                    ),
            )

        private fun path(name: String): Path = Path.of(required(name))

        private fun required(name: String): String =
            checkNotNull(System.getProperty(name)) { "$name is not set: the game test task sets it" }
    }
}
