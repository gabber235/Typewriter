package com.typewritermc.engine.events

import com.typewritermc.elements.Entry
import com.typewritermc.engine.Root
import com.typewritermc.engine.runtime.CompiledResourceGraph
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.events.Event
import com.typewritermc.events.Prioritized
import com.typewritermc.game.GameValue
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.Book
import com.typewritermc.library.Page
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import skirout.editor.v1.compiled_content.CompilationContext
import skirout.editor.v1.compiled_content.CompiledResourceKey
import kotlin.reflect.KClass

/**
 * The content of one applied publication: every published entry of [graph] with its priority, the book of its page and the
 * event its type argument names, the [values] the engine graph reads entry values from, and the [chains] through them.
 */
class CompiledContent(
    graph: CompiledResourceGraph,
    override val values: PublishedValues,
    override val chains: PublishedChains,
    override val publication: String? = null,
) : EngineContent {
    private val published: List<PublishedEntry<*>> =
        graph.elements.mapNotNull { (key, element) ->
            val entry = element as? Entry ?: return@mapNotNull null
            val page = graph.resources[CompiledResourceKey(source = entry.page.target.toSkir(), context = CompilationContext.Root)] as? Page

            @Suppress("UNCHECKED_CAST")
            val about = graph.typeArguments[key].orEmpty().firstOrNull { Event::class.java.isAssignableFrom(it.java) } as KClass<out Event>?
            PublishedEntry(
                ResourceIdentity(key.source.toResourceId(), InstancePath(key.context.instancePath.segments)),
                entry,
                if (entry is Prioritized) values.execution.priorityOf(key.source) else 0,
                about,
                page?.book?.target?.let { ResourceIdentity<Book>(it, InstancePath(key.context.instancePath.segments)) },
            )
        }
    private val byId = published.associateBy { it.id }
    private val game =
        graph.resources.entries
            .filter { (key, value) -> value is GameValue && key.context == CompilationContext.Root }
            .associate { (key, value) -> value::class to key.source.toResourceId() }

    @Suppress("UNCHECKED_CAST")
    override fun <E : Entry> entries(
        type: KClass<E>,
        about: KClass<out Event>?,
    ): List<PublishedEntry<E>> =
        published.filter {
            type.isInstance(it.entry) && (about == null || it.about == about)
        } as List<PublishedEntry<E>>

    override fun entry(id: ResourceIdentity<*>): PublishedEntry<*>? = byId[id]

    override fun gameValue(value: KClass<out GameValue>): ResourceId? = game[value]
}
