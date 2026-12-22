package com.typewritermc.engine.values.testing

import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.ResourceId
import java.time.Clock
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TestTimeSource

/**
 * One engine graph as a deployment runs it, holding no sessions, for reading published entries as handlers read them:
 * through its one entry reader, at the times [clock] gives.
 */
class EngineValues(
    clock: Clock = Clock.systemUTC(),
) {
    val graph = EngineGraph(Engine(EngineId("lobby")), emptyMap(), DemandGrace(10.seconds, TestTimeSource()), clock = clock)
    private var content: EngineContent? = null

    /** Applies [publication]. */
    fun publish(publication: FormulaPublication): EngineValues =
        apply {
            val applied = publication.content()
            content = applied
            graph.publish(applied)
        }

    /** The applied entry [id], as a candidate for [subject] in [context], read through the graph's entry reader. */
    fun <E : Entry> candidate(
        id: String,
        context: Context,
        subject: Protagonist = protagonist("alex"),
    ): Candidate<E> {
        val published = checkNotNull(content?.entry(ResourceIdentity<Entry>(ResourceId(id)))) { "$id is not an applied entry." }
        @Suppress("UNCHECKED_CAST")
        return Candidate(published.id as ResourceIdentity<E>, published.entry as E, published.priority, subject, context, graph.reader)
    }
}
