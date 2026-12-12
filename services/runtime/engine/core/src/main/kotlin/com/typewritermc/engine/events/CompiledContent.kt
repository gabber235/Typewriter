package com.typewritermc.engine.events

import com.typewritermc.elements.Entry
import com.typewritermc.engine.Root
import com.typewritermc.engine.runtime.CompiledResourceGraph
import com.typewritermc.engine.values.BookApplies
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.events.Event
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.Book
import com.typewritermc.library.Page
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import skirout.editor.v1.compiled_content.CompilationContext
import skirout.editor.v1.compiled_content.CompiledResourceKey
import kotlin.reflect.KClass

/**
 * The content of one applied publication: every published entry of [graph] with its page's priority, the event its type
 * argument names and its page's book, and the [values] the engine graph reads entry values from.
 */
class CompiledContent(
    graph: CompiledResourceGraph,
    override val values: PublishedValues,
) : EngineContent {
    private val published: List<PublishedEntry<*>> =
        graph.elements.mapNotNull { (key, element) ->
            val entry = element as? Entry ?: return@mapNotNull null
            val page = graph.resources[CompiledResourceKey(source = entry.page.target.toSkir(), context = CompilationContext.Root)] as? Page

            @Suppress("UNCHECKED_CAST")
            val about = graph.typeArguments[key].orEmpty().firstOrNull { Event::class.java.isAssignableFrom(it.java) } as KClass<out Event>?
            PublishedEntry(key.source.toResourceId(), entry, page?.priority ?: 0, about, page?.book?.target)
        }
    private val byId = published.associateBy { it.id }

    @Suppress("UNCHECKED_CAST")
    override fun <E : Entry> entries(
        type: KClass<E>,
        about: KClass<out Event>?,
    ): List<PublishedEntry<E>> =
        published.filter {
            type.isInstance(it.entry) && (about == null || it.about == about)
        } as List<PublishedEntry<E>>

    override fun entry(id: ResourceId): PublishedEntry<*>? = byId[id]

    override val books: Set<ResourceId> =
        graph.resources
            .filter { (key, resource) -> resource is Book && key.context == CompilationContext.Root }
            .mapTo(linkedSetOf()) { it.key.source.toResourceId() }

    context(reads: QueryReads<EngineState>)
    override fun applies(
        entry: PublishedEntry<*>,
        subject: Identity?,
    ): Boolean {
        val book = entry.book ?: return true
        // A session or an engine has no protagonist to ask about, so content always runs for it.
        val protagonist = subject as? Protagonist ?: return true
        return reads.read(BookApplies(book, protagonist))
    }
}
