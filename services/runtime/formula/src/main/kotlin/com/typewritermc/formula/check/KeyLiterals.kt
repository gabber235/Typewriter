package com.typewritermc.formula.check

import com.typewritermc.discovery.WrittenLiteral
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Member
import com.typewritermc.formula.syntax.Name
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse

// Values written out by name, such as `minecraft.block.diamond_ore`. One is read while the formula is checked, so the
// tree says which value stands where, and running it asks nothing.

/** The value [value] of the code type [definition], written out at [span]. */
data class KeyLiteral(
    val definition: TypeDefinitionId,
    /** The Kotlin value. */
    val value: Any,
    override val type: TypeUse,
    override val span: TextSpan,
) : CheckedExpression {
    override val parts: List<CheckedExpression> get() = emptyList()
}

/** [member] as a type or a value written out by name, or null when it is a plain member read. */
internal fun Checker.writtenOut(
    member: Member,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression? {
    caretIn(member, expected, scope)
    return qualifiedTypeValue(member, scope) ?: keyLiteral(member, scope)
}

/** Tells the caret when it stands in a value being written out by name, which has no meaning yet. */
private fun Checker.caretIn(
    member: Member,
    expected: TypeUse?,
    scope: Scope,
) {
    val caret = caret ?: return
    val names = chain(member) ?: return
    val domain = names.first()
    if (names.size > LITERAL_NAMES || domain.text !in caret.domains || hasMeaning(domain, scope)) return
    val family = names[1].text.takeIf { names.size == LITERAL_NAMES }
    caret.reach(names.last(), expected) { CaretPlace.Written(domain.text, family) }
}

/**
 * [member] as a value written out by name, or null when it is a plain member read. Everything its first name can mean
 * elsewhere wins, so a new extension never changes what a formula already says.
 */
private fun Checker.keyLiteral(
    member: Member,
    scope: Scope,
): CheckedExpression? {
    val (domain, family, written) = chain(member)?.takeIf { it.size == LITERAL_NAMES } ?: return null
    val literal = environment.literal(domain.text, family.text)?.takeUnless { hasMeaning(domain, scope) } ?: return null
    answer(domain, NameMeaning.CatalogType, emptyList())
    return when (val read = literal.read(written.text)) {
        is WrittenLiteral.Value -> {
            KeyLiteral(literal.type, read.value, literal.type.use(), member.span)
        }

        is WrittenLiteral.Refused -> {
            report(written.span, "formula_invalid_literal", read.message)
            Invalid(ERROR, member.span)
        }
    }
}

private fun Checker.hasMeaning(
    name: Name,
    scope: Scope,
): Boolean = name.span in referenceAt || isNamed(name.text, scope)

/** Whether anything but a value written out by name, or `engine`, is called [name] in [scope]. */
internal fun Checker.isNamed(
    name: String,
    scope: Scope,
): Boolean = scope.find(name) != null || isNamed(name)

/** Whether anything but a local, a value written out by name, a book or `engine` is called [name]. */
internal fun Checker.isNamed(name: String): Boolean =
    environment.inScope(name).isNotEmpty() ||
        outputsNamed(name, fields = true).isNotEmpty() || environment.functions(name).isNotEmpty() ||
        environment.catalogTypeNamed(name).isNotEmpty()

/** The domain, the family and the value itself. */
private const val LITERAL_NAMES = 3
