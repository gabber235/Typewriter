@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.BoundPath
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.expression.Expr
import com.typewritermc.expression.ExpressionFactory
import com.typewritermc.expression.Handled
import com.typewritermc.expression.MayBeMissing
import skirout.editor.v1.binding.BindingRef
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.PresentationNode
import kotlin.reflect.KClass

internal class RuntimePresentationBuildScope(
    private val state: PresentationBuildState,
    layout: AxisLayout,
    target: MutableList<PresentationNode>,
    private val checked: CheckedPresentationTemplate,
    private val base: BindingRef,
) : PresentationBuildScope,
    AxisLayout by layout {
    override fun <V, S : Any> field(
        name: String,
        scope: KClass<S>,
        nested: Map<NestedPresentationSlot, NestedPresentationScope>,
    ): PresentedField<V, S> = presentedField(name, scope, nested)

    override fun <V, S : Any> value(
        scope: KClass<S>,
        nested: Map<NestedPresentationSlot, NestedPresentationScope>,
    ): PresentedField<V, S> = presentedValue(scope, nested)

    override fun <V> boundPath(): Expr<BoundPath<V>, MayBeMissing> = placeOf(base, checked.type)

    private fun <V, S : Any> presentedField(
        name: String,
        scope: KClass<S>,
        nested: Map<NestedPresentationSlot, NestedPresentationScope>,
    ): PresentedField<V, S> = RuntimePresentedField(state, name, scope, nested, base.field(name), checked.field(name), this)

    private fun <V, S : Any> presentedValue(
        scope: KClass<S>,
        nested: Map<NestedPresentationSlot, NestedPresentationScope>,
    ): PresentedField<V, S> = RuntimePresentedField(state, "value", scope, nested, base, checked, this)

    internal fun presentation(body: Layout.() -> Unit): PresentationNode {
        val children = mutableListOf<PresentationNode>()
        state.withTarget(children) { state.scope(children, checked = checked, base = base).body() }
        return children.singleOrNull() ?: state.column(children)
    }

    override fun registerExpressions(factory: ExpressionFactory<*>) = state.expressions.register(factory)

    override fun <S : Any> expressions(scope: KClass<S>): S =
        state.expressions.create(scope, com.typewritermc.expression.inputExpression<Any?, MayBeMissing>(CONFIGURED_VALUE))

    override fun conditional(
        condition: Expr<Boolean, Handled>,
        whenFalse: ((PresentationBuildScope) -> Unit)?,
        body: (PresentationBuildScope) -> Unit,
    ) {
        // The typed scope of a whole presentation is also used inside its rows and parts, so this goes where that is.
        val target = state.currentTarget
        val whenTrueNodes = mutableListOf<PresentationNode>()
        state.withTarget(whenTrueNodes) { body(state.scope(whenTrueNodes)) }
        val whenFalseNode =
            whenFalse?.let { content ->
                val nodes = mutableListOf<PresentationNode>()
                state.withTarget(nodes) { content(state.scope(nodes)) }
                state.column(nodes)
            }
        target +=
            state.node(
                PresentationElement.createConditional(
                    condition = state.lower(condition, BOOLEAN_SLOT),
                    whenTrue = state.column(whenTrueNodes),
                    whenFalse = whenFalseNode,
                ),
            )
    }
}
