package com.typewritermc.presentation

import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.literal
import skirout.editor.v1.consequence.Recovery
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.type_catalog.DataValue

/**
 * What a press leads to, for everything a person can press: an operation, or an action in a button, a menu or a header.
 * Say what is true with [undoable], [repairable] or [forGood]. The editor decides from that what a person has to do
 * first, such as holding the button for longer the more is lost. An action that needs no thought has none.
 *
 * ```kotlin
 * button(literal("Reset progress"), emit(ResetProgress()) withConsequence forGood("Every player starts over."))
 * ```
 */
class Consequence internal constructor(
    internal val outcome: Expr<String, Handled>?,
    internal val recovery: Recovery,
    internal val readFirst: Expr<String, Handled>? = null,
) {
    /**
     * Shows [text] once a person asked for it, and goes on only from there. For what a person has to read because one
     * line cannot say it. It costs everyone a dialog each time, so prefer a clear outcome.
     */
    infix fun afterReading(text: Expr<String, Handled>): Consequence {
        require(readFirst == null) { "A consequence is read once." }
        return Consequence(outcome, recovery, text)
    }

    infix fun afterReading(text: String): Consequence = afterReading(literal(text))

    /** The wire form, whose texts [lower] turns into expressions of the slot they are told in. */
    internal fun wire(lower: (Expr<String, Handled>) -> ExpressionNode): skirout.editor.v1.consequence.Consequence {
        fun told(text: Expr<String, Handled>): ExpressionNode =
            lower(text).also { node ->
                require(node.literalText?.isBlank() != true) { "The text of a consequence cannot be blank." }
            }
        return skirout.editor.v1.consequence.Consequence(
            outcome = outcome?.let(::told),
            recovery = recovery,
            readFirst = readFirst?.let(::told),
        )
    }
}

/** Undo brings everything back. [outcome] tells what else happens when the label does not say it all. */
fun undoable(outcome: Expr<String, Handled>? = null): Consequence = Consequence(outcome, Recovery.UNDO)

fun undoable(outcome: String): Consequence = undoable(literal(outcome))

/** Undo cannot bring it back, but somebody can put it right by hand, such as access that was taken away. */
fun repairable(outcome: Expr<String, Handled>): Consequence = Consequence(outcome, Recovery.BY_HAND)

fun repairable(outcome: String): Consequence = repairable(literal(outcome))

/** Nobody can bring it back. */
fun forGood(outcome: Expr<String, Handled>): Consequence = Consequence(outcome, Recovery.NEVER)

fun forGood(outcome: String): Consequence = forGood(literal(outcome))

internal val ExpressionNode.literalText: String?
    get() = ((this as? ExpressionNode.LiteralWrapper)?.value as? DataValue.StringValueWrapper)?.value
