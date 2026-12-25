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

/** Whether the formula reads anything of where it runs. One that does not gives everyone the same, so it rolls once. */
val FormulaSite.runs: Boolean get() = inputs(emptySet()).isNotEmpty()
