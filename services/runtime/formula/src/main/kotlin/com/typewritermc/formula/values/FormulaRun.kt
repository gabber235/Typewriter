package com.typewritermc.formula.values

/**
 * What a formula rolls from beside its place: the same run rolls the same at one place however often it is asked, and
 * another run rolls anew. A formula that reads nothing of where it runs is always [Once].
 */
sealed interface FormulaRun {
    /** Nothing runs this again, so a place keeps its one roll, as a definition and an answer kept about a player do. */
    data object Once : FormulaRun

    /** The event, chain or stored work named [id]. */
    data class Of(
        val id: String,
    ) : FormulaRun
}

/**
 * Whether the place of the formula says where it runs, if only on which engine. One that does not gives everyone the same,
 * so it rolls once.
 */
val FormulaSite.runs: Boolean get() = expected.context.any { !inherits || it.name != "inherited" }
