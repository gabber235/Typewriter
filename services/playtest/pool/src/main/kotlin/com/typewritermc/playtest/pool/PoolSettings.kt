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
 * What the pool launches: Paper from [paperDir] with [pluginJar], every Paper with the playtest agent
 * [agentJar] and the JaCoCo agent [coverageAgentJar] (so each attempt's coverage can be read), clients as
 * [clientLaunch] describes, all on [java].
 */
internal class Launched(
    val java: Path,
    val paperDir: Path,
    val agentJar: Path,
    val coverageAgentJar: Path,
    val pluginJar: Path,
    val clientLaunch: Path,
)

/**
 * The game's parts: the pool keeps [clients] warm clients, each with a player of its own; [cgroup] is the cgroup the
 * run's tree gives the game, where each part runs in a leaf of its own (null where there is none), and [budget] is the
 * memory the parts may take together, the game cgroup's limit or half the machine.
 */
internal class GameParts(
    val clients: Int,
    val cgroup: Path? = null,
    val budget: MemoryBudget = cgroup?.let { PartLeaves(it).budget() } ?: MemoryBudget.halfTheMachine(),
)

/**
 * Where the pool lives, the [run] it serves and what it [launched]. The build starts the pool with every
 * `-Dplaytest.*` property its game test tasks set.
 */
internal class PoolSettings(
    val poolDir: Path,
    val run: ServedRun,
    val launched: Launched,
    /** How many clients the game runs, where its parts run and the memory they share. */
    val parts: GameParts,
    /** The packages of the build's own code, the only classes coverage counts. */
    val coveredPackages: List<String> = listOf("com.typewritermc"),
    /** What the build's game modules add to every Paper. */
    val paperAdditions: PaperAdditions = PaperAdditions(listOf()),
) {
    /** Where the ahead of time caches for the restart Papers' boots stay across runs. */
    val aotDir: Path get() = poolDir.resolve("aot")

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
                        coverageAgentJar = path("playtest.coverageAgent"),
                        pluginJar = path("playtest.plugin"),
                        clientLaunch = path("playtest.clientLaunch"),
                    ),
                parts =
                    GameParts(
                        clients = System.getProperty("playtest.clients", "3").toInt(),
                        cgroup = System.getProperty("playtest.cgroup")?.takeIf(String::isNotEmpty)?.let(Path::of),
                    ),
                coveredPackages = required("playtest.coveredPackages").split(",").filter(String::isNotEmpty),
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
