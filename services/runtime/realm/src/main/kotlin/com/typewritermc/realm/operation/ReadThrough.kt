package com.typewritermc.realm.operation

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.StoredReference
import com.typewritermc.formula.check.restating
import com.typewritermc.formula.syntax.readName
import com.typewritermc.formula.syntax.writtenName
import com.typewritermc.types.ResourceId

/**
 * This formula with the name of a use before every name of what [moved] into the book of that [use], as `open` becomes
 * `north_gate.open`, or null when it names nothing of that. The other names state what they were, so that only the name of
 * the use is looked up. Fails when it names one in a way that has no form through a use, such as after a dot. The variables
 * that [isMade] says are those whose things only a call of them makes.
 */
internal fun StoredFormula.readThrough(
    use: String,
    isMade: (ResourceId) -> Boolean,
    moved: (ResourceId) -> Boolean,
): StoredFormula? {
    if (references.none { it.names(moved) }) return null
    val text = StringBuilder()
    val kept = mutableListOf<StoredReference>()
    var cursor = 0
    references.sortedBy { it.at.start }.groupBy { it.at }.forEach { (at, here) ->
        if (at.start < cursor) return@forEach
        text.append(source, cursor, at.start)
        cursor = at.end
        val written = textAt(at)
        val through = here.any { it.names(moved) }
        if (through) requireForm(at, here.any { it.target?.let(isMade) == true })
        // Right after a dollar sign only a plain name ends by itself.
        val braced = through && text.endsWith('$')
        if (braced) text.append('{')
        val book = if (through) written.lengthOfBook() else 0
        text.append(written, 0, book)
        if (through) text.append(writtenName(use)).append('.')
        val start = text.length
        text.append(written, book, written.length)
        here.mapTo(kept) { it.copy(at = TextSpan(start, text.length)) }
        if (braced) text.append('}')
    }
    text.append(source, cursor, source.length)
    return StoredFormula(text.toString()).restating(kept)
}

/** Fails when what stands [at] a place in this formula cannot be read with the name of a use before it. */
private fun StoredFormula.requireForm(
    at: TextSpan,
    isMade: Boolean,
) {
    val name = textAt(at)
    val before = source.take(at.start).trimEnd()
    val after = source.drop(at.end)
    require(!before.endsWith('.') || before.endsWith("..")) {
        "`$source` reads `$name` after a dot, which does not work through a use. Write what is before the dot between brackets, " +
            "as in `$name(...)`, and try again."
    }
    require(!EVERY_ROW.containsMatchIn(after)) {
        "`$source` reads every row of `$name`, which only the book that has it can. Select what uses it as well."
    }
    require(!isMade || !after.trimStart().startsWith('(')) {
        "`$source` makes a new `$name`, which only the book that has it can. Select what uses it as well."
    }
}

private val EVERY_ROW = Regex("^\\s*\\??\\.\\s*`?all\\b")

private fun StoredReference.names(moved: (ResourceId) -> Boolean) = key == null && output == null && target?.let(moved) == true

/** How much of this name is that of the book before it, with the dot after that. */
private fun String.lengthOfBook(): Int {
    if (readName(this)?.book == null) return 0
    val end = if (startsWith('`')) indexOf('`', startIndex = 1) else 0
    return indexOf('.', startIndex = end) + 1
}
