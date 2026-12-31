package com.typewritermc.buildlogic.testing

import com.typewritermc.buildlogic.servicesDirectory
import org.gradle.api.Project
import org.gradle.api.file.ConfigurableFileCollection
import org.gradle.api.file.RegularFileProperty
import org.gradle.api.provider.ListProperty
import org.gradle.api.provider.Property
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.InputFile
import org.gradle.api.tasks.InputFiles
import org.gradle.api.tasks.Internal
import org.gradle.api.tasks.Optional
import org.gradle.api.tasks.PathSensitive
import org.gradle.api.tasks.PathSensitivity
import org.gradle.api.tasks.SourceSetContainer
import org.gradle.api.tasks.testing.Test
import org.gradle.kotlin.dsl.getByType
import org.gradle.kotlin.dsl.named
import org.gradle.kotlin.dsl.newInstance
import org.gradle.kotlin.dsl.register
import java.io.File

/** Joins the patterns in the variables testBalloon reads its selection from. */
private const val PATTERN_SEPARATOR = "\u2b25"
private const val INCLUDE = "TESTBALLOON_INCLUDE_PATTERNS"
private const val EXCLUDE = "TESTBALLOON_EXCLUDE_PATTERNS"

/** Every element of [suite]; the `/` says what separates the parts of the pattern. */
private fun elementsOf(suite: String) = "/$suite/*"

/** What shares out the suites of a project, read again as the tests run, so a new list never makes Gradle configure again. */
abstract class TestSelection {
    @get:Input abstract val project: Property<String>

    /** The sources that declare the suites. */
    @get:InputFiles @get:PathSensitive(PathSensitivity.RELATIVE) abstract val sources: ConfigurableFileCollection

    /** How long suites take: a project path, a suite and its seconds per line. */
    @get:InputFile @get:PathSensitive(PathSensitivity.NONE) abstract val seconds: RegularFileProperty

    /** `-Ptypewriter.tests`: only the suites it names run. */
    @get:InputFile @get:Optional @get:PathSensitive(PathSensitivity.NONE) abstract val list: RegularFileProperty

    /** The patterns the `test` task leaves out. */
    @get:Input abstract val skipped: ListProperty<String>

    internal fun part(group: Int): Part? {
        val path = project.get()
        val found = sources.asFileTree.filter { it.extension == "kt" }.flatMapTo(sortedSetOf()) { suitesIn(it.readText()) }
        val known =
            seconds.get().asFile.readLines().filter { it.isNotBlank() && !it.startsWith("#") }.map { it.split('\t') }
                .filter { it[0] == path }.associate { it[1] to it[2].toDouble() }
        val listed = list.orNull?.asFile?.readText()?.let { listedSuites(it, path) }
        return TestShares.of(path, found, known, skipped.get(), listed).part(group)
    }
}

/**
 * Makes `test` run its suites in up to [GROUPS] processes side by side, as the tasks `testGroup1` and on. Forks of one
 * task cannot do this: testBalloon finds every suite through one entry point, so a single fork runs them all.
 *
 * `test --tests <pattern>` still runs the pattern in `test` itself. The properties that select and record:
 * `-Ptypewriter.tests=<file>` runs only the listed suites, `-Ptypewriter.cases=short|full` says how long the long tests
 * search, `-Ptypewriter.seed=<number>` repeats the searches of a full run, and `-Ptypewriter.record=<folder>` writes the
 * lines each suite runs.
 */
fun Project.testInGroups() {
    val path = buildTreePath
    val cases = providers.gradleProperty("typewriter.cases").getOrElse("short")
    check(cases == "short" || cases == "full") { "typewriter.cases is `short` or `full`, not `$cases`" }
    val seed = providers.gradleProperty("typewriter.seed").orNull
    val list = providers.gradleProperty("typewriter.tests").map { layout.projectDirectory.file(it) }
    // A record names no line of the build logic itself.
    val isRecorded = !projectDir.startsWith(servicesDirectory.resolve("build-logic"))
    val record = providers.gradleProperty("typewriter.record").orNull?.takeIf { isRecorded }
    // The tasks named on the command line are those of the outermost build, which an included build does not see.
    val outermost = generateSequence(gradle) { it.parent }.last()
    val focused = outermost.startParameter.taskNames.any { it == "--tests" || it.startsWith("--tests=") }

    val test = tasks.named<Test>("test")
    test.configure {
        systemProperty("typewriter.cases", cases)
        seed?.let { systemProperty("typewriter.seed", it) }
        // A test gets one minute by itself. A long search takes more on a busy machine, and so does the first
        // test of a suite on one of GitHub's, which also makes what the others share. This only ends what hangs.
        systemProperty("kotlinx.coroutines.test.default_timeout", if (cases == "full") "15m" else "5m")
    }
    val groups =
        (1..GROUPS).map { number ->
            tasks.register<Test>("testGroup$number") {
                group = "verification"
                description = "Runs group $number of the tests of this project."
                runLike(test.get())
                val selection =
                    objects.newInstance<TestSelection>().apply {
                        project.set(path)
                        sources.from(this@testInGroups.extensions.getByType<SourceSetContainer>().named("test").map { it.allSource })
                        seconds.set(servicesDirectory.resolve("config/test-seconds.tsv"))
                        this.list.set(list)
                        skipped.set(filter.excludePatterns)
                    }
                inputs.property("group", number)
                inputs.files(selection.sources).withPropertyName("suiteSources").withPathSensitivity(PathSensitivity.RELATIVE)
                inputs.file(selection.seconds).withPropertyName("suiteSeconds").withPathSensitivity(PathSensitivity.NONE)
                inputs.file(selection.list).withPropertyName("suiteList").withPathSensitivity(PathSensitivity.NONE).optional()
                // A list that is wrong runs on to the action below, whose failure says why, where Gradle hides one of a condition.
                onlyIf("the project has tests for this group") {
                    val part = runCatching { selection.part(number) }
                    part.isFailure || part.getOrNull() != null
                }
                // A full run searches from a new seed, so a passed one proves nothing about the next.
                if (cases == "full" || record != null) outputs.upToDateWhen { false }
                doFirst {
                    val part = checkNotNull(selection.part(number))
                    val run = this as Test
                    val skipped = run.environment[EXCLUDE]?.toString()
                    if (part.only.isNotEmpty()) {
                        run.environment(INCLUDE, part.only.joinToString(PATTERN_SEPARATOR, transform = ::elementsOf))
                    }
                    if (part.except.isNotEmpty()) {
                        val others = part.except.joinToString(PATTERN_SEPARATOR, transform = ::elementsOf)
                        run.environment(EXCLUDE, listOfNotNull(skipped, others).joinToString(PATTERN_SEPARATOR))
                    }
                }
                if (record != null) recordLines(File(record).resolve(path.replace(':', '+')))
            }
        }
    if (!focused) {
        test.configure {
            dependsOn(groups)
            onlyIf("its groups run the tests") { false }
        }
    }
}

/** Takes over what a module set on its `test` task, so only once its build script ran. */
private fun Test.runLike(test: Test) {
    check(project.state.executed) { "$path was made before the build script of its project ran, so it would miss what that sets on `test`." }
    testClassesDirs = test.testClassesDirs
    classpath = test.classpath
    workingDir = test.workingDir
    maxHeapSize = test.maxHeapSize
    javaLauncher.set(test.javaLauncher)
    jvmArgs(test.jvmArgs.orEmpty())
    // Gradle's own plugins give theirs to every test task, and such a one may hold the task it belongs to.
    jvmArgumentProviders.addAll(test.jvmArgumentProviders.filterNot { it.javaClass.name.startsWith("org.gradle.") })
    systemProperties(test.systemProperties)
    // What a module declares its tests read, beyond their classes.
    inputs.files(test.inputs.files).withPropertyName("testInputs").withPathSensitivity(PathSensitivity.RELATIVE)
    filter { test.filter.excludePatterns.forEach(::excludeTestsMatching) }
}
