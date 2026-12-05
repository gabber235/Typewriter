package com.typewritermc.engine.events

import com.typewritermc.elements.Entry
import com.typewritermc.events.EntryReader
import com.typewritermc.events.EntryScope
import com.typewritermc.events.Event
import com.typewritermc.identity.Identity
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ValuePath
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
 * The content an engine runs, as its event runtime reads it: the published entries, whom each applies to, and the entry
 * reader every scope of them reads through. Every answer is an inline read of the publication it belongs to, so a
 * verdict decides on one publication however a hot publish races it.
 */
interface EngineContent {
    /** The entry reader of this publication. */
    val reader: EntryReader

    /** The published entries of [type]; with [about], only those about that event. */
    fun <E : Entry> entries(
        type: KClass<E>,
        about: KClass<out Event>? = null,
    ): List<PublishedEntry<E>>

    /** The published entry [id], or null when this publication does not hold it. */
    fun entry(id: ResourceId): PublishedEntry<*>?

    /**
     * Whether [entry] applies to [subject]: its book's condition holds for a protagonist, or for a session's protagonist.
     * Any other subject, or none, gets every entry.
     */
    fun applies(
        entry: PublishedEntry<*>,
        subject: Identity?,
    ): Boolean

    companion object {
        /** No content: what an engine runs before its first publication. */
        val EMPTY: EngineContent =
            object : EngineContent {
                override val reader: EntryReader = Unpublished

                override fun <E : Entry> entries(
                    type: KClass<E>,
                    about: KClass<out Event>?,
                ): List<PublishedEntry<E>> = emptyList()

                override fun entry(id: ResourceId): PublishedEntry<*>? = null

                override fun applies(
                    entry: PublishedEntry<*>,
                    subject: Identity?,
                ): Boolean = false
            }
    }
}

/** The entry reader before the first publication, which has no entries it could read. */
private object Unpublished : EntryReader {
    override fun read(
        scope: EntryScope<*>,
        path: ValuePath,
    ): Any? = error("${scope.entry.name} is read before any publication.")

    override fun has(
        scope: EntryScope<*>,
        path: ValuePath,
    ): Boolean = error("${scope.entry.name} is read before any publication.")

    override fun items(
        scope: EntryScope<*>,
        path: ValuePath,
    ): List<ItemId> = error("${scope.entry.name} is read before any publication.")
}
