package com.typewritermc.configuration

import com.typewritermc.dsl.TypewriterDsl
import com.typewritermc.expression.Expr
import com.typewritermc.expression.MissingPolicy
import skirout.editor.v1.type_catalog.RelativeFieldPattern

/** The literal type comes from the field declaration, independently of its validation receiver. */
typealias FieldRules<T, Scope> = context(FieldSource<T>) Scope.() -> Unit

@DslMarker
annotation class FieldSourceDsl

@FieldSourceDsl
class FieldSource<T> internal constructor(
    internal val fallback: (T) -> Unit,
    internal val initializer: (() -> T) -> Unit,
)

context(slot: FieldSource<T>)
fun <T> default(value: T) = slot.fallback(value)

context(slot: FieldSource<T>)
fun <T> initialize(create: () -> T) = slot.initializer(create)

typealias Configuration<Scope> = Scope.() -> Unit
typealias TextConfiguration = Configuration<Text>
typealias NumberConfiguration<N> = Configuration<Number<N>>
typealias ConfigurationPredicate<Expressions> = Expressions.() -> Expr<Boolean, MissingPolicy>

/**
 * Declares validation for authored values through either portable expressions or native Kotlin predicates.
 * [rule] publishes an expression recipe for shared evaluation. [check] retains a server callback that requires
 * complete native inputs. Both return a declaration that is registered when [RuleDeclaration.error] supplies a diagnostic.
 */
@TypewriterDsl
interface Field<V, Expressions> {
    fun rule(predicate: ConfigurationPredicate<Expressions>): RuleDeclaration

    fun check(predicate: (V) -> Boolean): RuleDeclaration

    fun oneOf(values: Iterable<V>)
}

interface GenericValueConfigurationScope<T> : Field<T, GenericValueExpressions<T>> {
    fun whenText(configure: TextConfiguration)
}

fun <V, Expressions> Field<V, Expressions>.oneOf(
    first: V,
    vararg remaining: V,
) {
    oneOf(listOf(first) + remaining)
}

interface RuleDeclaration {
    fun error(
        message: String,
        at: RelativeFieldPattern? = null,
    )
}

interface Text : Field<String, TextExpressions> {
    fun nonEmpty()

    fun nonBlank()

    fun minimumLength(value: Int)

    fun maximumLength(value: Int)

    fun lengthBetween(
        minimum: Int,
        maximum: Int,
    )

    fun minimumLines(value: Int)

    fun maximumLines(value: Int)

    fun singleLine()

    fun regex(pattern: String)

    fun startsWith(prefix: String)

    fun endsWith(suffix: String)
}

interface Number<N> : Field<N, NumberExpressions<N>> {
    fun minimum(
        value: N,
        inclusive: Boolean = true,
    )

    fun maximum(
        value: N,
        inclusive: Boolean = true,
    )

    fun between(
        minimum: N,
        maximum: N,
    )

    fun positive()

    fun nonNegative()
}
