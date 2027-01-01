package com.typewritermc.engine.events

import com.typewritermc.elements.Entry
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.events.Event
import com.typewritermc.game.GameValue
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.Book
import com.typewritermc.types.ResourceId
import kotlin.reflect.KClass

/**
 * One published entry as handlers see it: [priority] is what its configurations say, [about] is the event its type argument
 * names (`CancelableEventEntry<BlockBreak>` is about `BlockBreak`), and [book] is the book of its page, whose condition
 * decides whom it applies to; null when its page is not known, so it applies to everyone.
 */
class PublishedEntry<out E : Entry>(
    val id: ResourceIdentity<E>,
    val entry: E,
    val priority: Int,
    val about: KClass<out Event>? = null,
    val book: ResourceIdentity<Book>? = null,
)

/** From the least to the most important: by priority, and in one order when that is the same. */
internal val BY_PRECEDENCE: Comparator<PublishedEntry<*>> =
    compareBy({ it.priority }, { it.id.resource.value }, {
        it.id.path.segments
            .joinToString("/")
    })

/**
 * The content an engine runs, as its event runtime reads it: the published entries and the values the engine graph
 * reads entry values from.
 */
interface EngineContent {
    /** The values of this publication, which the engine graph reads entry values and formulas from; null for none. */
    val values: PublishedValues? get() = null

    /** How chains pass this publication's entries and what they carry there; null for content without declared types. */
    val chains: PublishedChains? get() = null

    /** The id of this publication, or null for content that was never published. */
    val publication: String? get() = null

    /** The published entries of [type]; with [about], only those about that event. */
    fun <E : Entry> entries(
        type: KClass<E>,
        about: KClass<out Event>? = null,
    ): List<PublishedEntry<E>>

    /** The published entry [id], or null when this publication does not hold it. */
    fun entry(id: ResourceIdentity<*>): PublishedEntry<*>?

    /** The one resource of the type [value], something of the game, or null when this publication has none. */
    fun gameValue(value: KClass<out GameValue>): ResourceId? = null

    companion object {
        /** No content: what an engine runs before its first publication. */
        val EMPTY: EngineContent =
            object : EngineContent {
                override fun <E : Entry> entries(
                    type: KClass<E>,
                    about: KClass<out Event>?,
                ): List<PublishedEntry<E>> = emptyList()

                override fun entry(id: ResourceIdentity<*>): PublishedEntry<*>? = null
            }
    }
}
