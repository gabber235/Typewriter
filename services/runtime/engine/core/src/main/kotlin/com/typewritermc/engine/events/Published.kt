package com.typewritermc.engine.events

import com.typewritermc.elements.Entry
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.events.Event
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Identity
import com.typewritermc.types.ResourceId
import kotlin.reflect.KClass

/**
 * One published entry as handlers see it: [priority] is inherited from its page, [about] is the event its type argument
 * names (`CancelableEventEntry<BlockBreak>` is about `BlockBreak`), and [book] is the book whose condition decides whom
 * it applies to.
 */
class PublishedEntry<out E : Entry>(
    val id: ResourceId,
    val entry: E,
    val priority: Int,
    val about: KClass<out Event>? = null,
    val book: ResourceId? = null,
)

/**
 * The content an engine runs, as its event runtime reads it: the published entries, whom each applies to, and the
 * values the engine graph reads entry values from.
 */
interface EngineContent {
    /** The values of this publication, which the engine graph reads entry values and formulas from; null for none. */
    val values: PublishedValues? get() = null

    /** The published entries of [type]; with [about], only those about that event. */
    fun <E : Entry> entries(
        type: KClass<E>,
        about: KClass<out Event>? = null,
    ): List<PublishedEntry<E>>

    /** Every book of this publication, whose conditions decide whom its entries apply to. */
    val books: Set<ResourceId> get() = emptySet()

    /** The published entry [id], or null when this publication does not hold it. */
    fun entry(id: ResourceId): PublishedEntry<*>?

    /**
     * Whether [entry] applies to [subject]: its book's condition holds for a protagonist. Any other subject, such as a
     * session or an engine, or none, gets every entry. It reads the engine graph through [reads], so whoever asks reruns
     * when the answer changes.
     */
    context(reads: QueryReads<EngineState>)
    fun applies(
        entry: PublishedEntry<*>,
        subject: Identity?,
    ): Boolean

    companion object {
        /** No content: what an engine runs before its first publication. */
        val EMPTY: EngineContent =
            object : EngineContent {
                override fun <E : Entry> entries(
                    type: KClass<E>,
                    about: KClass<out Event>?,
                ): List<PublishedEntry<E>> = emptyList()

                override fun entry(id: ResourceId): PublishedEntry<*>? = null

                context(reads: QueryReads<EngineState>)
                override fun applies(
                    entry: PublishedEntry<*>,
                    subject: Identity?,
                ): Boolean = false
            }
    }
}
