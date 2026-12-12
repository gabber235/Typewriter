import com.typewritermc.buildlogic.servicesDirectory
import com.typewritermc.playtest.launch.PoolFile
import com.typewritermc.playtest.launch.PoolProcess
import java.nio.file.Path
import java.util.Properties
import java.util.UUID
import javax.inject.Inject

// Game requirements: tests in the `gameTest` source set run against real Minecraft clients on a
// stepped Paper, which the game pool boots. They are slow and need a desktop, so `check` leaves them
// out; `cargo xtask e2e playtest` runs the framework's own, and `cargo xtask e2e game` the product's.
plugins {
    id("com.typewritermc.basic-conventions")
}

val gameTest = sourceSets.create("gameTest")

configurations.named(gameTest.implementationConfigurationName) { extendsFrom(configurations.getByName("testImplementation")) }
configurations.named(gameTest.runtimeOnlyConfigurationName) { extendsFrom(configurations.getByName("testRuntimeOnly")) }
kotlin.target.compilations.named("gameTest") { associateWith(kotlin.target.compilations.getByName("main")) }

/** A resolvable path to one part of the game another project builds. */
fun gamePart(
    name: String,
    path: String,
    configuration: String,
): NamedDomainObjectProvider<ResolvableConfiguration> {
    val scope =
        configurations.dependencyScope("${name}Scope") {
            dependencies.add(project.dependencies.project(mapOf("path" to path, "configuration" to configuration)))
        }
    return configurations.resolvable(name) { extendsFrom(scope.get()) }
}

val poolPart = gamePart("playtestPool", ":playtest-pool", "runtimeElements")
val paperPart = gamePart("playtestPaper", ":playtest-paper", "patchedPaper")
val agentPart = gamePart("playtestAgent", ":playtest-agent", "runtimeElements")
val pluginPart = gamePart("playtestPlugin", ":playtest-plugin", "playtestPlugin")
val clientLaunchPart = gamePart("playtestClientLaunch", ":playtest-client", "playtestClientLaunch")

/**
 * The game suite a module's requirements belong to: `playtest` for the framework's own modules (under
 * `services/playtest`), whose Papers need no stack, and `game` for the product's, which run inside it.
 */
fun Project.gameSuite(): String = if (projectDir.startsWith(servicesDirectory.resolve("playtest"))) "playtest" else "game"

/**
 * The suite this build runs (`-Pplaytest.suite`, which `cargo xtask e2e <suite>` passes): only that
 * suite's modules run their requirements, and its Papers carry only their additions. A build that names
 * none runs every module's requirements on one pool.
 */
val runSuite: String? = providers.gradleProperty("playtest.suite").orNull

/** Whether this module's requirements run in this build: it belongs to the suite the build runs. */
val inRun = runSuite == null || project.gameSuite() == runSuite

/**
 * How this module's requirements are judged. [pacing] says what a requirement whose windows hold at
 * another tick at another pace does: `gates` (the default) fails it, `reports` lists it without
 * blocking, for a module whose code still waits on work no tick waits for.
 *
 * ```
 * gameRequirements {
 *     pacing.set("reports")
 * }
 * ```
 */
abstract class GameRequirements {
    abstract val pacing: Property<String>
}

val gameRequirements = extensions.create<GameRequirements>("gameRequirements").apply { pacing.convention("gates") }

/**
 * What this module adds to the Paper the pool boots: [pluginJars] go into `plugins/`, [files] into
 * Paper's folder at the paths it names, and [environment] is set for Paper's process. Every module's
 * gameTest shares the build's pool and its Paper, so the pool takes the union of the additions of every
 * module of the suite the build runs; two modules that disagree on a file or a variable fail before
 * Paper starts.
 *
 * A value only the run knows, such as a path the running stack publishes, comes from the environment the
 * game suite runs in through [fromRun]: the build never reads it, so the game build needs no stack.
 *
 * ```
 * gamePaper {
 *     pluginJars.from(project(":loader-distribution"))
 *     environment.put("TYPEWRITER_CONFIG_FILE", fromRun("TYPEWRITER_CONFIG_FILE"))
 * }
 * ```
 */
abstract class GamePaper
    @Inject
    constructor(
        private val project: Project,
    ) {
        abstract val pluginJars: ConfigurableFileCollection

        abstract val environment: MapProperty<String, String>

        /** The files that go into Paper's folder, by their path in it. */
        val files: CopySpec = project.copySpec()

        fun files(action: Action<CopySpec>) = action.execute(files)

        /** The variable [name] of the environment the game suite runs in, which the pool fills in as Paper boots. */
        fun fromRun(name: String): String = "\${$name}"
    }

val gamePaper = extensions.create<GamePaper>("gamePaper", project)

val paperAdditionsDir = layout.buildDirectory.dir("playtest/paper-additions")

/** This module's files for Paper's folder, as the pool reads them: `files/` of its additions. */
val paperAdditionFiles =
    tasks.register<Sync>("playtestPaperFiles") {
        description = "Collects the files this module adds to the Paper of the game pool."
        into(paperAdditionsDir.map { it.dir("files") })
        into("plugins") { from(gamePaper.pluginJars) }
        with(gamePaper.files)
    }

/** This module's environment for Paper, as the pool reads it from its additions: `env.properties`. */
abstract class WritePaperEnvironment : DefaultTask() {
    @get:Input abstract val environment: MapProperty<String, String>

    @get:OutputFile abstract val file: RegularFileProperty

    @TaskAction
    fun write() {
        val properties = Properties().apply { putAll(environment.get()) }
        file.get().asFile.outputStream().use { properties.store(it, null) }
    }
}

val paperAdditionEnvironment =
    tasks.register<WritePaperEnvironment>("playtestPaperEnvironment") {
        description = "Writes the environment this module sets for the Paper of the game pool."
        environment.set(gamePaper.environment)
        file.set(paperAdditionsDir.map { it.file("env.properties") })
    }

configurations.consumable("playtestPaperAdditions") {
    outgoing.artifact(paperAdditionsDir) { builtBy(paperAdditionFiles, paperAdditionEnvironment) }
}

// The additions of every module of the run's suite reach the pool, whichever of their gameTest tasks starts it.
val allPaperAdditionsScope = configurations.dependencyScope("playtestAllPaperAdditionsScope")
rootProject.subprojects.forEach { gameModule ->
    if (runSuite != null && gameModule.gameSuite() != runSuite) return@forEach
    gameModule.pluginManager.withPlugin("com.typewritermc.game-test") {
        dependencies.add(
            allPaperAdditionsScope.name,
            dependencies.project(mapOf("path" to gameModule.path, "configuration" to "playtestPaperAdditions")),
        )
    }
}
val allPaperAdditions = configurations.resolvable("playtestAllPaperAdditions") { extendsFrom(allPaperAdditionsScope.get()) }

/**
 * One run per build: every gameTest task of the build, in whichever project, reports into the same run
 * file under the same run id, as their test JVMs share one pool. The run owns that pool: the first
 * gameTest task to run starts it, and the build's end closes it, so Gradle exits, and `cargo xtask`
 * gives up the heavy lock, only once the pool and its game are gone. A pool that crashed is not started
 * again: the sessions after it fail at once, and its run file reads cut short.
 */
abstract class GameRun :
    BuildService<GameRun.Params>,
    AutoCloseable {
    interface Params : BuildServiceParameters {
        val id: Property<String>
    }

    val id: String get() = parameters.id.get()

    private var started = false
    private var pool: PoolProcess? = null

    /** Starts the run's pool from [parts], unless an earlier gameTest task of the build started it. */
    @Synchronized
    fun ensurePool(parts: GameParts) {
        if (started) return
        started = true
        pool =
            PoolProcess.start(
                PoolProcess.command(parts.java.get(), parts.properties(), parts.pool.asPath),
                Path.of(parts.logs.get(), "pool.log"),
                Path.of(parts.poolDir.get(), PoolFile.NAME),
                id,
            )
    }

    /** Ends the pool's run, as the build ends: the pool stops its game and exits, or is killed. */
    @Synchronized
    override fun close() {
        pool?.close()
    }
}

val gameRun =
    gradle.sharedServices.registerIfAbsent("playtestGameRun", GameRun::class) {
        // `cargo xtask e2e game` names the run, so it tells its run file from one an earlier run left;
        // a build outside xtask makes a fresh one.
        parameters.id.set(providers.gradleProperty("playtest.runId").orElse(UUID.randomUUID().toString()))
    }

/** The `-Dplaytest.*` properties of the run, which the session reads and the build's pool starts with. */
abstract class GameParts : CommandLineArgumentProvider {
    @get:Classpath abstract val pool: ConfigurableFileCollection

    @get:InputFiles @get:PathSensitive(PathSensitivity.RELATIVE) abstract val paper: ConfigurableFileCollection

    @get:Classpath abstract val agent: ConfigurableFileCollection

    @get:Classpath abstract val plugin: ConfigurableFileCollection

    @get:InputFiles @get:PathSensitive(PathSensitivity.NONE) abstract val clientLaunch: ConfigurableFileCollection

    /** Every game module's additions to Paper, one folder each. */
    @get:InputFiles @get:PathSensitive(PathSensitivity.RELATIVE) abstract val paperAdditions: ConfigurableFileCollection

    @get:Input abstract val java: Property<String>

    /** How many warm clients the pool keeps. */
    @get:Input abstract val clients: Property<Int>

    @get:Internal abstract val runId: Property<String>

    @get:Internal abstract val poolDir: Property<String>

    @get:Internal abstract val testRun: Property<String>

    /** The run's logs folder: the pool's, every Paper's and every client's. */
    @get:Internal abstract val logs: Property<String>

    /** Attempts of each requirement; absent, a failed attempt runs again up to 4 in total. */
    @get:Internal abstract val repeat: Property<String>

    /** The requirements the quarantine holds: they run once and never block. */
    @get:Internal abstract val quarantine: Property<String>

    /** The file of lines the change added; a requirement it touched runs again at each of [paces]. */
    @get:Internal abstract val touched: Property<String>

    /** The paces, in milliseconds between ticks, a touched requirement whose attempts passed runs at once more each. */
    @get:Internal abstract val paces: Property<String>

    /** Whether a window held at another tick at another pace gates or reports, as the module's [GameRequirements] say. */
    @get:Internal abstract val pacing: Property<String>

    override fun asArguments() = properties().map { (name, value) -> "-D$name=$value" }

    /** Every property by its full name. */
    fun properties(): Map<String, String> =
        (
            mapOf(
                "poolDir" to poolDir.get(),
                "java" to java.get(),
                "paper" to paper.singleFile.path,
                "agent" to agent.singleFile.path,
                "plugin" to plugin.singleFile.path,
                "clientLaunch" to clientLaunch.singleFile.path,
                "paperAdditions" to paperAdditions.files.joinToString(File.pathSeparator) { it.path },
                "clients" to clients.get().toString(),
                "run" to runId.get(),
                "testRun" to testRun.get(),
                "logs" to logs.get(),
            ) +
                listOf(
                    "repeat" to repeat,
                    "quarantine" to quarantine,
                    "touched" to touched,
                    "paces" to paces,
                    "pacing" to pacing,
                )
                    .mapNotNull { (name, value) -> value.orNull?.let { name to it } }
        ).mapKeys { (name, _) -> "playtest.$name" }
}

tasks.register<Test>("gameTest") {
    description = "Runs the game requirements against real Minecraft clients on a stepped Paper."
    group = "verification"
    // A module outside the suite the build runs takes nothing in: Gradle builds what a skipped task
    // takes in all the same, and that build would run beside the suite (see gameTestBuild).
    if (!inRun) {
        testClassesDirs = files()
        classpath = files()
        onlyIf("its module is in the suite the build runs") { false }
        return@register
    }
    testClassesDirs = gameTest.output.classesDirs
    classpath = gameTest.runtimeClasspath
    // The game's state lives outside Gradle's view, so a game run is never up to date.
    outputs.upToDateWhen { false }
    // `cargo xtask e2e game --only` selects across every game module, so a module may hold none of
    // the selected requirements. Whether a selected id matched nothing is the whole run's question,
    // and xtask's selection check (`results::selection_matches`) answers it from the run file.
    filter.isFailOnNoMatchingTests = false
    // The test JVM only drives the game and compares what it reports; the clients and Paper hold the
    // game's memory.
    maxHeapSize = "512m"
    usesService(gameRun)
    val parts =
        objects.newInstance<GameParts>().apply {
            pool.from(poolPart)
            paper.from(paperPart)
            agent.from(agentPart)
            plugin.from(pluginPart)
            clientLaunch.from(clientLaunchPart)
            paperAdditions.from(allPaperAdditions)
            java.set(javaToolchains.launcherFor { languageVersion.set(JavaLanguageVersion.of(25)) }.map { it.executablePath.asFile.path })
            // `cargo xtask e2e game --clients 1` passes `-Pplaytest.clients=1`: a pool of one client.
            clients.set(providers.gradleProperty("playtest.clients").map(String::toInt).orElse(3))
            runId.set(gameRun.map { it.id })
            poolDir.set(servicesDirectory.resolve("build/playtest/pool").path)
            // `cargo xtask e2e game` names the run file it gates on; other runs keep theirs in the build.
            testRun.set(providers.gradleProperty("playtest.testRun").orElse(servicesDirectory.resolve("build/playtest/test_run.json").path))
            // It names a logs folder of the run's own too; other runs share one in the build.
            logs.set(providers.gradleProperty("playtest.logs").orElse(servicesDirectory.resolve("build/playtest/logs").path))
            repeat.set(providers.gradleProperty("playtest.repeat"))
            quarantine.set(providers.gradleProperty("playtest.quarantine"))
            // `cargo xtask e2e game` writes it against the merge base with the default branch.
            touched.set(providers.gradleProperty("playtest.touched"))
            // `cargo xtask e2e` names the paces a touched requirement runs at again.
            paces.set(providers.gradleProperty("playtest.paces"))
            pacing.set(gameRequirements.pacing)
        }
    jvmArgumentProviders += parts
    // The build's pool runs before the first test JVM starts, which only connects to it.
    doFirst { gameRun.get().ensurePool(parts) }
}

// `cargo xtask e2e game` builds everything gameTest runs in a Gradle of its own first, so the Kotlin
// compile daemons end with that Gradle and hold no memory while the suite runs.
val gameTestBuild =
    tasks.register("gameTestBuild") {
        description = "Builds everything gameTest runs, and runs nothing."
        group = "build"
        if (inRun) {
            dependsOn(gameTest.output, gameTest.runtimeClasspath, poolPart, paperPart, agentPart, pluginPart, clientLaunchPart, allPaperAdditions)
        }
    }

// The game build needs no running stack, so the stack's builds and this one can share one Gradle.
// `check` runs where no stack runs, which holds that requirement.
tasks.named("check") { dependsOn(gameTestBuild) }
