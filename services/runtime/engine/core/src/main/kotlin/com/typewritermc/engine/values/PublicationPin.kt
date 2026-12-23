package com.typewritermc.engine.values

import com.typewritermc.engine.events.EngineContent
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext

/**
 * Holds what runs in this context to the publication it was asked for: a graph read that would answer from another one
 * throws [PublicationReplaced] instead. Work without a pin reads whatever is applied when it reads.
 */
internal class PublicationPin(
    private val publication: String,
) : AbstractCoroutineContextElement(PublicationPin) {
    /** Whether something here met another publication, also when the code that did caught the failure. */
    @Volatile
    var replaced: Boolean = false
        private set

    fun holds(content: EngineContent): Boolean = content.publication == publication

    /** Throws unless [content] is of the pinned publication. */
    fun check(content: EngineContent) {
        if (holds(content)) return
        replaced = true
        throw PublicationReplaced(publication)
    }

    companion object Key : CoroutineContext.Key<PublicationPin>
}

/** The publication that something runs for is no longer the applied one. */
internal class PublicationReplaced(
    publication: String,
) : IllegalStateException("Publication $publication is no longer applied.")
