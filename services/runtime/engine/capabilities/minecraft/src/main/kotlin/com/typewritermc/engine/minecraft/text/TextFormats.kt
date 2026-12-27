package com.typewritermc.engine.minecraft.text

import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Key
import com.typewritermc.stored.Reported
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.replace
import com.typewritermc.types.TypewriterType

// Every server reads rich text with the Adventure its version has, and an older one shows a newer tag as the text it is.

/** A way to write formatted text. */
@JvmInline
@TypewriterType(id = "54d519515131400b88bbb5cbc05c42f9")
value class TextFormat(
    val name: String,
)

/** The [NEWER_TAGS] a server does not know. */
@TypewriterType(id = "e8a0a671d5264d85b68b0d529e6b1b97")
data class TextFormatFacts(
    val unknownTags: Set<String>,
)

/** The formats [engine] reads, each with what it lacks there. */
@TypewriterType(id = "0e953ab2fab245938d9fab1be1871d06")
data class TextFormatReport(
    @Key override val engine: Engine,
    val formats: Map<TextFormat, TextFormatFacts>,
) : ServerReport

@Transaction
context(tx: GuardedTransaction)
fun reportTextFormats(
    report: TextFormatReport,
    run: String,
) {
    tx.replace(textFormatReport(report.engine), report, run)
}

object TextFormats : Reported<TextFormat, TextFormatReport, TextFormatFacts>(
    key = TextFormat::class,
    report = TextFormatReport::class,
    fact = TextFormatFacts::class,
    label = "text format",
    named = TextFormat::name,
    facts = TextFormatReport::formats,
)

@TypewriterDynamicProvider
object TextFormatReports : DynamicProvider {
    override fun Dynamics.register() {
        reported(TextFormats)
        warns(RichText::class, TextFormats, { MINI_MESSAGE }) { text, facts -> tagProblem(text, facts) }
    }
}

/** What a creator should know when [text] uses a tag the server lacks. */
internal fun tagProblem(
    text: RichText,
    facts: TextFormatFacts,
): String? {
    val unknown = tagsIn(text.text).filter { it in facts.unknownTags }
    val tags = unknown.joinToString { "`<$it>`" }
    return when (unknown.size) {
        0 -> null
        1 -> "$tags shows as plain text, because the server is too old for it."
        else -> "$tags show as plain text, because the server is too old for them."
    }
}

val MINI_MESSAGE = TextFormat("MiniMessage")

/**
 * The tags that not every supported version knows. Adventure 4.20, which Minecraft 1.21.4 has, knows all others. Add a
 * tag here once a newer Adventure brings one.
 */
val NEWER_TAGS: Set<String> = setOf("head", "sprite")
