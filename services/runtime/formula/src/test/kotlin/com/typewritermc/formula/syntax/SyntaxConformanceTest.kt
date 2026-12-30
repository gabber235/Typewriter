package com.typewritermc.formula.syntax

import com.typewritermc.testkit.repositoryFixture
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.io.path.readText

/**
 * Reads the shared formulas of skir-src/editor/v1/fixtures/formula_syntax_conformance.json. The panel reads the same
 * ones with its own parser, so the colors, brackets and problems a creator sees belong to the text the Realm checks.
 */
val SyntaxConformanceTest by testSuite {
    val fixture = repositoryFixture("skir-src/editor/v1/fixtures").resolve("formula_syntax_conformance.json")
    val cases = Json.parseToJsonElement(fixture.readText()).jsonArray.map { it.jsonObject }

    for ((index, case) in cases.withIndex()) {
        val source = case.getValue("source").jsonPrimitive.content
        test("$index: the panel and the Realm read the same in ${JsonPrimitive(source.take(60))}") {
            val parsed =
                when (val grammar = case.getValue("grammar").jsonPrimitive.content) {
                    "expression" -> parseExpression(source)
                    "changes" -> parseChanges(source)
                    "type" -> parseType(source)
                    else -> error("The fixture names an unknown grammar $grammar")
                }
            Lexer(source).tokens().joinToString(" ") { it.written() } shouldBe case.getValue("tokens").jsonPrimitive.content
            parsed.root.written() shouldBe case.getValue("tree").jsonPrimitive.content
            parsed.problems.map { "${it.span.start}-${it.span.end}: ${it.message}" } shouldBe
                case.getValue("problems").jsonArray.map { it.jsonPrimitive.content }
        }
    }
}

private fun written(
    kind: String,
    node: IntRange,
    text: String = "",
    children: List<String> = emptyList(),
): String {
    val said = if (text.isEmpty()) kind else "$kind(${JsonPrimitive(text)})"
    val inner = if (children.isEmpty()) "" else children.joinToString(" ", "[", "]")
    return "$said@${node.first}-${node.last}$inner"
}

private fun Token.written(): String = written(kind.name, start..end, text, pieces.map { it.written() })

private fun StringPiece.written(): String =
    when (this) {
        is StringPiece.Chars -> written("Chars", span.start..span.end, text)
        is StringPiece.Hole -> written("Hole", span.start..span.end, format.orEmpty(), tokens.map { it.written() })
    }

private fun FormulaNode.node(
    kind: String,
    text: String = "",
    vararg children: FormulaNode?,
): String = node(kind, children.filterNotNull(), text)

private fun FormulaNode.node(
    kind: String,
    children: List<FormulaNode>,
    text: String = "",
): String = written(kind, span.start..span.end, text, children.map { it.written() })

@Suppress("CyclomaticComplexMethod") // One line for each kind of node.
private fun FormulaNode.written(): String =
    when (this) {
        is Expression -> writtenExpression()
        is TypeNode -> writtenType()
        is TemplatePart.Text -> node("chars")
        is TemplatePart.Hole -> node("hole", format.orEmpty(), value)
        is Argument -> node("argument", if (name == null) "" else "=", name, value)
        is LetCondition -> node("letCondition", "", binding, value)
        is WhenArm -> node("arm", patterns + listOfNotNull(guard, body), if (guard == null) "" else "if")
        is WhenPattern.Is -> node("isPattern", listOf(type) + bindings.orEmpty())
        is WhenPattern.In -> node("inPattern", "", value)
        is WhenPattern.Value -> node("valuePattern", "", value)
        is WhenPattern.Else -> node("elsePattern")
        is Let -> node("let", "", binding, value, otherwise)
        is LocalFunction -> node("function", listOf(name) + parameters + listOfNotNull(result, body), if (result == null) "" else ":")
        is NameBinding -> node("binding", "", name, type)
        is Destructuring -> node("destructuring", parts)
        is ParameterNode -> node("parameter", "", name, type)
        is CaseNode -> node("unionCase", listOf(name) + fields)
    }

@Suppress("CyclomaticComplexMethod") // One line for each kind of node.
private fun Expression.writtenExpression(): String =
    when (this) {
        is Name -> node("name", text)
        is Literal -> node("literal", value.kind())
        is StringTemplate -> node("template", parts)
        is Member -> node("member", if (safe) "?." else ".", target, name)
        is Index -> node("indexing", "", target, index)
        is Call -> node("call", listOf(callee) + arguments + listOfNotNull(trailing), if (trailing == null) "" else "{}")
        is Assignment -> node("assignment", if (onlyIfAbsent) "?=" else "${operation?.symbol.orEmpty()}=", target, value)
        is Binary -> node("binary", operator.symbol, left, right)
        is ChainedComparison -> node("comparison", listOf(first) + rest.map { it.second }, rest.joinToString(" ") { it.first.symbol })
        is Unary -> node("unary", operator.symbol, value)
        is TypeTest -> node("typeTest", if (negated) "!is" else "is", value, type)
        is SafeCast -> node("cast", "as?", value, type)
        is If -> node("ifElse", "", condition, then, otherwise)
        is When -> node("when", listOfNotNull(subject) + arms, if (subject == null) "" else "subject")
        is Block -> node("block", lines)
        is Lambda -> node("lambda", parameters + body)
        is ListLiteral -> node("list", items)
        is MapLiteral -> node("map", entries.flatMap { listOf(it.first, it.second) })
        is Shorthand -> node("shorthand", path)
        is Error -> node("error", message)
    }

private fun LiteralValue.kind(): String =
    when (this) {
        is LiteralValue.Integer -> "integer"
        is LiteralValue.Decimal -> "decimal"
        is LiteralValue.Text -> "text"
        is LiteralValue.Bool -> "bool"
        LiteralValue.Null -> "null"
    }

private fun TypeNode.writtenType(): String =
    when (this) {
        is NamedType -> node("namedType", name + arguments, "${name.size}")
        is NullableType -> node("nullableType", "", value)
        is FunctionType -> node("functionType", context + parameters + result, "${context.size}")
        is RecordType -> node("recordType", fields)
        is UnionType -> node("unionType", (fields + cases).sortedBy { it.span.start })
        is ErrorType -> node("errorType", message)
    }
