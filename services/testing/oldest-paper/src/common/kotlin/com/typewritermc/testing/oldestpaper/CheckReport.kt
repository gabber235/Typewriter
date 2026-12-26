package com.typewritermc.testing.oldestpaper

/** What the check [name] found on the server: it held when there are no [problems]. */
data class Checked(
    val name: String,
    val problems: List<String>,
)

/** These as `cargo xtask e2e oldest-paper` reads them: a line each, with its outcome, its name and why it failed, between tabs. */
fun List<Checked>.report(): String = joinToString("") { it.line() + "\n" }

private fun Checked.line(): String {
    if (problems.isEmpty()) return "passed\t${name.onOneLine()}"
    val more = problems.size - MAX_PROBLEMS
    val said = problems.take(MAX_PROBLEMS) + listOfNotNull("and $more more".takeIf { more > 0 })
    return "failed\t${name.onOneLine()}\t${said.joinToString("; ") { it.onOneLine() }}"
}

private fun String.onOneLine(): String = replace(SPACE, " ").trim()

private val SPACE = Regex("\\s+")

/** A check over every item type can fail for each of them; this many say what is wrong. */
const val MAX_PROBLEMS = 20
