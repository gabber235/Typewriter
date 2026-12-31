package com.typewritermc.buildlogic.testing

import kotlin.math.ceil

/** The most groups the tests of one project run in, side by side. */
internal const val GROUPS = 4

/**
 * Below this much test time a further process costs more than it saves: each loads its classes and catalogs again, which
 * takes a module of game types up to ten seconds, and takes a worker that another project could use.
 */
private const val SECONDS_PER_GROUP = 20.0

/** What a suite counts for when `config/test-seconds.tsv` does not name it. */
private const val UNKNOWN_SECONDS = 0.3

/** What one group runs: [only] these suites when it names any, and otherwise every suite but those in [except]. */
internal data class Part(
    val only: List<String>,
    val except: List<String>,
)

/** The suites of one project, shared out over groups that take about equally long. */
internal class TestShares private constructor(
    val groups: List<List<String>>,
    private val seconds: Map<String, Double>,
    private val fromList: Boolean,
) {
    fun seconds(suite: String): Double = seconds[suite] ?: UNKNOWN_SECONDS

    /**
     * What group [number], counted from 1, runs, or null when the project needs fewer groups. The last group of a whole
     * run names no suites and leaves out those of the others, so a suite nobody found still runs there.
     */
    fun part(number: Int): Part? =
        when {
            number > groups.size -> null
            fromList -> Part(groups[number - 1], emptyList())
            number == groups.size -> Part(emptyList(), groups.dropLast(1).flatten())
            else -> Part(groups[number - 1], emptyList())
        }

    companion object {
        /**
         * Shares out the [found] suites of [project] by their [seconds], or only the [listed] ones when there is a list.
         * [skipped] are the patterns the test task leaves out, such as measurements with a task of their own.
         */
        fun of(
            project: String,
            found: Set<String>,
            seconds: Map<String, Double>,
            skipped: List<String>,
            listed: Set<String>?,
        ): TestShares {
            val leftOut = skipped.map { pattern -> Regex(pattern.split('*').joinToString(".*", transform = Regex::escape)) }
            val runnable = found.filterNot { suite -> leftOut.any { it.matches(suite) } }.toSet()
            val missing = listed.orEmpty() - runnable
            check(missing.isEmpty()) { "The test list names suites that `$project:test` does not have: ${missing.sorted().joinToString()}" }
            val wanted = listed ?: runnable
            if (listed != null && wanted.isEmpty()) return TestShares(emptyList(), seconds, fromList = true)

            fun length(suite: String) = seconds[suite] ?: UNKNOWN_SECONDS
            val count = ceil(wanted.sumOf(::length) / SECONDS_PER_GROUP).toInt().coerceIn(1, GROUPS)
            val groups = List(count) { mutableListOf<String>() }
            // The longest first, each into the group with the least so far; names break ties, so every run agrees.
            for (suite in wanted.sortedWith(compareByDescending(::length).thenBy { it })) {
                groups.minBy { group -> group.sumOf(::length) }.add(suite)
            }
            // A group that names no suite runs all of them, so only a whole run has one, and only once.
            return TestShares(groups.filter { it.isNotEmpty() }.ifEmpty { listOf(emptyList<String>()) }, seconds, fromList = listed != null)
        }
    }
}

private val SUITE = Regex("""^(?:(?:internal|private|public) )?val (\w+)(?:: TestSuite)? by testSuite\b""", RegexOption.MULTILINE)
private val PACKAGE = Regex("""^package ([\w.]+)""", RegexOption.MULTILINE)

/** The full names of the top level suites a Kotlin [source] declares. */
internal fun suitesIn(source: String): List<String> {
    val inPackage = PACKAGE.find(source)?.let { "${it.groupValues[1]}." }.orEmpty()
    return SUITE.findAll(source).map { inPackage + it.groupValues[1] }.toList()
}

/** The suites of [project] in a test [list], which has a project path, a tab and a suite's full name on every line. */
internal fun listedSuites(
    list: String,
    project: String,
): Set<String> =
    list
        .lineSequence()
        .filter(String::isNotBlank)
        .map { line ->
            line.split('\t').also { check(it.size == 2) { "The test list needs `<project path><tab><suite>` on every line, not `$line`" } }
        }.filter { (path, _) -> path == project }
        .mapTo(sortedSetOf()) { (_, suite) -> suite.trim() }
