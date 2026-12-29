package com.typewritermc.formula

import kotlin.reflect.KClass

/**
 * On a link field of an entry: what a chain carries on once it follows one of those links. Each output is named after its
 * type, so `Chosen` is read as `question.chosen`. An entry gives all of the [outputs]. It can leave out one
 * of the [optional] ones, which a formula then reads as null.
 *
 * ```kotlin
 * @Produces(Chosen::class, optional = [Tip::class])
 * override val triggers: List<Link>
 * ```
 *
 * Codegen registers this as a provider's `produces` does, and emits an `XOutputs` object with a typed `Output` for each,
 * as in `complete(QuestionEntryOutputs.chosen.of(Chosen(2)))`. An output whose type depends on the entry's own type
 * arguments is registered by hand.
 */
@Target(AnnotationTarget.PROPERTY)
@Retention(AnnotationRetention.BINARY)
annotation class Produces(
    vararg val outputs: KClass<*>,
    val optional: Array<KClass<*>> = [],
)
