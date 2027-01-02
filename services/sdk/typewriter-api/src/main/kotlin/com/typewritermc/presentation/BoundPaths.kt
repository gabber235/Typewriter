package com.typewritermc.presentation

import com.typewritermc.authoring.BoundPath
import com.typewritermc.expression.Expr
import com.typewritermc.expression.MayBeMissing
import com.typewritermc.formula.Var
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import skirout.editor.v1.binding.BindingRef
import skirout.editor.v1.expression.ExpressionInput
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.TypeTemplate

/**
 * The place of this field, for an event a server fills it with: `emit(UsePlayerNameAction(player, name.input.boundPath()))`.
 * It reads nothing, so an empty field has a place too. It is missing where the field is not saved in a resource.
 *
 * A click whose event names a place saves for the user who clicked, against what they saw. Naming it permits nothing.
 */
fun <V> PresentationInput<V, *>.boundPath(): Expr<BoundPath<V>, MayBeMissing> = placeOf(binding, expectedType())

/**
 * The place of this variable for the plain value it takes. Filling it replaces a formula the author had there, and undoing
 * the fill brings the formula back. Show the button only while the variable is plain to leave formulas alone, see
 * [PlainValue.isPlain].
 */
@JvmName("variableBoundPath")
fun <V, C> PresentationInput<Var<V, C>, *>.boundPath(): Expr<BoundPath<V>, MayBeMissing> =
    placeOf(binding, requireNotNull(expectedType() as? TypeTemplate.NamedWrapper).value.arguments.first())

/**
 * This place for one [kind] of what it takes, for an event that only ever makes that kind: a place for any item also takes
 * a game item. The button then works for a field that takes nothing else, too. The place itself must take the kind.
 */
fun <V, Kind : V> Expr<BoundPath<V>, MayBeMissing>.narrowedTo(kind: NamedTypeUse): Expr<BoundPath<Kind>, MayBeMissing> =
    Expr { environment ->
        val place =
            requireNotNull(lower(environment) as? ExpressionNode.BoundPathWrapper) {
                "Only the place of a field can be narrowed, before anything else is done with it."
            }
        ExpressionNode.createBoundPath(input = place.value.input, type = kind.use.toTemplate())
    }

private fun PresentationInput<*, *>.expectedType(): TypeTemplate =
    requireNotNull(expected) { "Only a field of the presented type has a place to fill." }

internal fun <V> placeOf(
    field: BindingRef,
    type: TypeTemplate,
): Expr<BoundPath<V>, MayBeMissing> {
    val input = ExpressionInput(binding = field.bindingId, path = field.path)
    return Expr { ExpressionNode.createBoundPath(input = input, type = type) }
}

/** The field this is the place of. */
internal fun Expr<out BoundPath<*>, MayBeMissing>.field(): BindingRef {
    val place =
        requireNotNull(toNode() as? ExpressionNode.BoundPathWrapper) { "Actions are for the place of a field." }
    return BindingRef(bindingId = place.value.input.binding, path = place.value.input.path)
}
