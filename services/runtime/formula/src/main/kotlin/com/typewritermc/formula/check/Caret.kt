package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Lexer
import com.typewritermc.formula.syntax.Name
import com.typewritermc.formula.syntax.StringPiece
import com.typewritermc.formula.syntax.Token
import com.typewritermc.formula.syntax.TokenKind
import com.typewritermc.formula.syntax.keywords
import skirout.editor.v1.type_catalog.TypeUse

// Completion checks the text with a name of its own where the caret stands, so the caret means whatever the checker
// makes of a name there. Text the checker never reads as a name, such as a comment, then has nothing to complete.

/**
 * Where the caret stands in a formula's text. [source] is that text with an unknown name in place of the word at the
 * caret; bind and check it, not the text the creator wrote.
 */
class CaretPoint internal constructor(
    val source: String,
    /** The unknown name in [source]. */
    internal val at: TextSpan,
    /** The word's part before the caret, which a completion has to continue. */
    internal val typed: String,
    /** The word in the text the creator wrote. */
    internal val word: TextSpan,
    /** Where a `.` before the word starts in the text the creator wrote, or null without one. */
    internal val dot: Int?,
    /** Whether the word is a text hole without braces, as in `"$name"`, which holds one plain name only. */
    internal val inShortHole: Boolean,
)

/** Where a caret at [caret], counted in UTF-16 units, stands in [source], or null where no name can be written. */
fun caretPoint(
    source: String,
    caret: Int,
): CaretPoint? {
    if (caret !in 0..source.length) return null
    val word = numbersAfterDot(source, caret) ?: wordAt(source, caret) ?: return null
    val before = source.substring(0, word.start)
    val marker = generateSequence("_caret") { "${it}_" }.first { it !in source }
    return CaretPoint(
        source = before + marker + source.substring(word.end),
        at = TextSpan(word.start, word.start + marker.length),
        typed = source.substring(word.start, caret).trim('`'),
        word = word,
        dot = before.trimEnd().takeIf { it.endsWith('.') }?.lastIndex,
        inShortHole = before.endsWith('$'),
    )
}

/** The name at [caret], an empty one where none stands, or null in a number. */
private fun wordAt(
    source: String,
    caret: Int,
): TextSpan? {
    val touched = Lexer(source).tokens().withHoles().filter { caret in it.start..it.end }
    if (touched.any { it.kind == TokenKind.Integer || it.kind == TokenKind.Decimal }) return null
    return touched.firstOrNull { it.kind == TokenKind.Identifier || it.text in keywords }?.span ?: TextSpan(caret, caret)
}

/**
 * The digits and dots around [caret] that follow a name and a dot, or null when it stands elsewhere. No member starts with
 * a digit, so they are the start of a value written out by name, such as `minecraft.version.1.21`, that needs backticks.
 */
private fun numbersAfterDot(
    source: String,
    caret: Int,
): TextSpan? {
    fun isNumeric(char: Char) = char in '0'..'9' || char == '.'
    val before = source.substring(0, caret).takeLastWhile(::isNumeric)
    val written = before + source.substring(caret).takeWhile(::isNumeric)
    val start = caret - before.length
    val afterName = source.substring(0, start).lastOrNull()?.let { it.isLetterOrDigit() || it == '_' || it == '`' } == true
    val isValue = before.startsWith('.') && written.getOrNull(1)?.let { it in '0'..'9' } == true
    return if (afterName && isValue) TextSpan(start + 1, start + written.length) else null
}

/** These tokens and those of every text hole in them. */
private fun List<Token>.withHoles(): List<Token> =
    flatMap { token -> listOf(token) + token.pieces.filterIsInstance<StringPiece.Hole>().flatMap { it.tokens.withHoles() } }

/** What a name at the caret can be. */
internal sealed interface CaretPlace {
    /** A value, a function or a constructor, read in [scope]. */
    data class Value(
        val scope: Scope,
    ) : CaretPlace

    /** A member of [target], which was read in [scope], after `?.` when [safe]. */
    data class Member(
        val target: CheckedExpression,
        val safe: Boolean,
        val scope: Scope,
    ) : CaretPlace

    /** What follows [domain] in a value written out by name, or follows its [family] when that is written too. */
    data class Written(
        val domain: String,
        val family: String? = null,
    ) : CaretPlace

    /** A name of the imported book that goes by [book]. */
    data class InBook(
        val book: String,
        /** Whether only a type can stand there. */
        val wantsType: Boolean = false,
    ) : CaretPlace

    /** A type, or one of the cases of [cases]. */
    data class Type(
        val cases: TypeUse?,
    ) : CaretPlace

    /** A code type of the extension [qualifier] names. */
    data class QualifiedType(
        val qualifier: List<String>,
    ) : CaretPlace
}

/** Learns what the name at [at] can be while a formula is checked. */
internal class Caret(
    private val at: TextSpan,
    /** The names values written out by name start with. */
    val domains: Set<String> = emptySet(),
) {
    /** Every type something wants there, one for each candidate of a call. */
    val expected = linkedSetOf<TypeUse>()

    /** The first place the checker found the name in, or null when it never got there. */
    var place: CaretPlace? = null
        private set

    fun reach(
        name: Name,
        wanted: TypeUse? = null,
        found: () -> CaretPlace,
    ) {
        if (name.span != at) return
        if (wanted != null && !wanted.mentionsError()) expected += wanted
        if (place == null) place = found()
    }
}
