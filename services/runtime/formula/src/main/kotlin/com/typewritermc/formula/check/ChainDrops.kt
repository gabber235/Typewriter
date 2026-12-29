package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Assignment
import com.typewritermc.formula.syntax.Binary
import com.typewritermc.formula.syntax.BinaryOperator
import com.typewritermc.formula.syntax.Binding
import com.typewritermc.formula.syntax.Call
import com.typewritermc.formula.syntax.ChainedComparison
import com.typewritermc.formula.syntax.Condition
import com.typewritermc.formula.syntax.Expression
import com.typewritermc.formula.syntax.If
import com.typewritermc.formula.syntax.Index
import com.typewritermc.formula.syntax.Lambda
import com.typewritermc.formula.syntax.Let
import com.typewritermc.formula.syntax.LetCondition
import com.typewritermc.formula.syntax.Line
import com.typewritermc.formula.syntax.ListLiteral
import com.typewritermc.formula.syntax.Literal
import com.typewritermc.formula.syntax.LiteralValue
import com.typewritermc.formula.syntax.LocalFunction
import com.typewritermc.formula.syntax.MapLiteral
import com.typewritermc.formula.syntax.Member
import com.typewritermc.formula.syntax.Name
import com.typewritermc.formula.syntax.SafeCast
import com.typewritermc.formula.syntax.StringTemplate
import com.typewritermc.formula.syntax.TemplatePart
import com.typewritermc.formula.syntax.TypeTest
import com.typewritermc.formula.syntax.Unary
import com.typewritermc.formula.syntax.When
import com.typewritermc.formula.syntax.parseChanges
import com.typewritermc.types.ResourceId
import com.typewritermc.formula.syntax.Block as BlockNode

// What changes drop leaves the chain. As with a `let`, a chain has to know that before it knows a type, so it is found in the
// text alone. Whether a name holds something that ends for good is only asked where it is read.

/**
 * What these changes of [entry] drop of all that chains bring it and of what they keep themselves: true for what is dropped
 * on every way through them, false for what is perhaps still there. An output goes by its name or by what formulas remember
 * it by. One that is dropped by another name is only found while running.
 */
fun StoredFormula.droppedOutputs(entry: ResourceId): Map<OutputName, Boolean> {
    if (DROP !in source) return emptyMap()
    val drops = WrittenDrops(entry, references.associateBy { it.at })
    val root = parseChanges(source).root as? Expression ?: return emptyMap()
    val always = if (root is BlockNode) drops.changes(root.lines) else drops.after(root, emptySet())
    return drops.found.associateWith { it in always }
}

private class WrittenDrops(
    private val entry: ResourceId,
    private val references: Map<TextSpan, StoredReference>,
) {
    /** Everything that some way through the changes drops. */
    val found = linkedSetOf<OutputName>()

    /** What the [lines] of the changes themselves drop for certain. Each `let` among them is one the changes keep. */
    fun changes(lines: List<Line>): Set<OutputName> {
        val always = linkedSetOf<OutputName>()
        var kept = emptySet<String>()
        var mayEnd = false
        for (line in lines) {
            val dropped = after(line, kept)
            if (!mayEnd) always += dropped
            if (line !is Let) continue
            line.otherwise?.let { if (!it.refuses()) mayEnd = true }
            val names = line.binding.written()
            // From here on the name is of something else.
            val again = names.mapTo(hashSetOf()) { OutputName(entry, it) }
            always -= again
            found -= again
            kept = kept + names
        }
        return always
    }

    private fun after(
        line: Line,
        kept: Set<String>,
    ): Set<OutputName> =
        when (line) {
            is Expression -> {
                after(line, kept)
            }

            is Let -> {
                line.otherwise?.let { after(it, kept) }
                after(line.value, kept)
            }

            is LocalFunction -> {
                perhaps(line.body, kept - line.parameters.map { it.name.text }.toSet())
            }
        }

    /** What is gone for certain once [node] ran, where [kept] are the names that mean a `let` the changes keep. */
    fun after(
        node: Expression,
        kept: Set<String>,
    ): Set<OutputName> =
        when (node) {
            is BlockNode -> {
                afterLines(node.lines, kept)
            }

            is If -> {
                afterIf(node, kept)
            }

            is When -> {
                afterWhen(node, kept)
            }

            is Lambda -> {
                perhaps(node.body, kept - node.parameters.flatMap { it.written() }.toSet())
            }

            is Binary -> {
                val right = after(node.right, kept)
                after(node.left, kept) + if (node.operator in SHORT) emptySet() else right
            }

            is Call -> {
                setOfNotNull(dropped(node, kept)?.also { found += it }) + afterAll(node.parts(), kept)
            }

            else -> {
                afterAll(node.parts(), kept)
            }
        }

    /** Only what both ways through it drop is gone for certain. */
    private fun afterIf(
        node: If,
        kept: Set<String>,
    ): Set<OutputName> {
        val otherwise = node.otherwise?.let { after(it, kept) }.orEmpty()
        val then = after(node.then, kept - node.condition.names())
        return after(node.condition.value(), kept) + (then intersect otherwise)
    }

    /** Which of its arms runs, if any, is not looked into, so each only drops perhaps. */
    private fun afterWhen(
        node: When,
        kept: Set<String>,
    ): Set<OutputName> {
        node.arms.forEach { arm -> (listOfNotNull(arm.guard) + arm.body).forEach { perhaps(it, kept) } }
        return node.subject?.let { after(it.value(), kept) }.orEmpty()
    }

    /** As [changes] does for the lines of a block inside them, whose own names stay in it. */
    private fun afterLines(
        lines: List<Line>,
        kept: Set<String>,
    ): Set<OutputName> {
        val always = linkedSetOf<OutputName>()
        var outside = kept
        var mayEnd = false
        for (line in lines) {
            val dropped = after(line, outside)
            if (!mayEnd) always += dropped
            if (line !is Let) continue
            line.otherwise?.let { if (!it.refuses()) mayEnd = true }
            outside = outside - line.binding.written().toSet()
        }
        return always
    }

    private fun afterAll(
        nodes: List<Expression>,
        kept: Set<String>,
    ): Set<OutputName> = nodes.flatMapTo(linkedSetOf()) { after(it, kept) }

    /** Looks at [node], which may not run, or more than once. */
    private fun perhaps(
        node: Expression,
        kept: Set<String>,
    ): Set<OutputName> = emptySet<OutputName>().also { after(node, kept) }

    /** The output [call] drops, or null when it drops something else or nothing. */
    private fun dropped(
        call: Call,
        kept: Set<String>,
    ): OutputName? {
        val written = call.droppedTarget() ?: return null
        if (written is Member) {
            val producer = (written.target as? Name)?.let { references[it.span] }?.takeIf { it.output == null }?.target
            return producer?.let { OutputName(it, written.name.text) }
        }
        if (written !is Name) return null
        val stored = references[written.span] ?: return OutputName(entry, written.text).takeIf { written.text in kept }
        return stored.target?.let { producer -> stored.output?.let { OutputName(producer, it) } }
    }
}

/** What `club.drop()` or `drop(club)` drops, or null when this has neither form. */
internal fun Call.droppedTarget(): Expression? {
    if (trailing != null) return null
    val given = arguments.singleOrNull()
    val (named, written) =
        when (val callee = callee) {
            is Member -> if (arguments.isEmpty()) callee.name to callee.target else return null
            is Name -> if (given?.name == null) callee to given?.value else return null
            else -> return null
        }
    return written.takeIf { named.text == DROP }
}

/** Whether this is an `else` that refuses the changes, after which no link is followed. */
private fun Expression.refuses(): Boolean {
    val asked =
        (this as? Call)
            ?.takeIf { (it.callee as? Name)?.text == REQUIRE }
            ?.arguments
            ?.firstOrNull()
            ?.value
    return ((asked as? Literal)?.value as? LiteralValue.Bool)?.value == false
}

private fun Condition.names(): Set<String> =
    (this as? LetCondition)
        ?.binding
        ?.written()
        .orEmpty()
        .toSet()

private fun Condition.value(): Expression =
    when (this) {
        is LetCondition -> value
        is Expression -> this
    }

/** What of this always runs with it, in that order. */
private fun Expression.parts(): List<Expression> =
    when (this) {
        is Call -> listOf(callee) + arguments.map { it.value } + listOfNotNull(trailing)
        is Member -> listOf(target)
        is Index -> listOf(target, index)
        is Assignment -> listOf(target, value)
        is Unary -> listOf(value)
        is TypeTest -> listOf(value)
        is SafeCast -> listOf(value)
        else -> listed()
    }

/** What of this always runs with it, for one that is written as a list of any length. */
private fun Expression.listed(): List<Expression> =
    when (this) {
        is ChainedComparison -> listOf(first) + rest.map { it.second }
        is StringTemplate -> parts.filterIsInstance<TemplatePart.Hole>().map { it.value }
        is ListLiteral -> items
        is MapLiteral -> entries.flatMap { listOf(it.first, it.second) }
        else -> emptyList()
    }

private val SHORT = setOf(BinaryOperator.And, BinaryOperator.Or, BinaryOperator.Elvis)
private const val REQUIRE = "require"
