package com.typewritermc.formula

/**
 * Declares an object whose public functions and properties are formula functions. Codegen emits one provider that
 * lists them, with signatures in the catalog's type forms, so the realm checks and runs what the Kotlin code declares.
 * A receiver becomes the function's first context slot, named `this`.
 */
@Target(AnnotationTarget.CLASS)
@Retention(AnnotationRetention.BINARY)
annotation class TypewriterFormulaProvider

/** The name formulas use for a function or property, when a Kotlin member of the receiver would hide that name. */
@Target(AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY)
@Retention(AnnotationRetention.BINARY)
annotation class TypewriterFormulaName(
    val name: String,
)

/**
 * Marks a `kotlin.time.Instant` parameter of a formula function that receives the time of the evaluation calling it.
 * Formulas never pass it: it is left out of the signature. Every call of one evaluation receives the same time. A formula
 * calling it has no answer where there is no time, so a function takes it only when its answer depends on the clock.
 */
@Target(AnnotationTarget.VALUE_PARAMETER)
@Retention(AnnotationRetention.BINARY)
annotation class EvaluationTime

/**
 * Marks a `kotlin.random.Random` parameter of a formula function that receives the random stream of the evaluation
 * calling it. Formulas never pass it: it is left out of the signature. Every call of one evaluation draws the next numbers
 * of one stream, and evaluating the same thing again draws the same ones, so a function takes its chance from nowhere else.
 */
@Target(AnnotationTarget.VALUE_PARAMETER)
@Retention(AnnotationRetention.BINARY)
annotation class EvaluationRandom
