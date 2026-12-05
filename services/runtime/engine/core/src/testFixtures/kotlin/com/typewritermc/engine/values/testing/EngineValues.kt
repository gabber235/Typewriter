package com.typewritermc.engine.values.testing

import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.EngineFormulas
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.EntryValueReader
import com.typewritermc.engine.values.tracked
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.ResourceId
import java.util.concurrent.atomic.AtomicInteger
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TestTimeSource

/**
 * One engine graph as a deployment runs it, holding no sessions, for reading published entries: handlers read them
 * through its one entry reader, and a [derive] reads them tracked, counting its runs.
 */
class EngineValues {
    private val time = TestTimeSource()
    val graph = EngineGraph(Engine(EngineId("lobby")), emptySet(), 10.seconds, time = time)
    private var content: EngineContent? = null

    /** Applies [publication], its formulas calling what [formulas] gives. */
    fun publish(
        publication: FormulaPublication,
        formulas: EngineFormulas = fixtureFormulas,
    ): EngineValues =
        apply {
            val applied = publication.content(formulas)
            content = applied
            graph.publish(applied)
        }

    /** Applies [applied], such as a publication with records not loaded yet. */
    fun publish(applied: EngineContent): EngineValues =
        apply {
            content = applied
            graph.publish(applied)
        }

    /** The applied entry [id], as a candidate for [subject] in [context], read through the graph's entry reader. */
    fun <E : Entry> candidate(
        id: String,
        context: Context,
        subject: Protagonist = protagonist("alex"),
    ): Candidate<E> {
        val published = published(id)
        @Suppress("UNCHECKED_CAST")
        return Candidate(published.id, published.entry as E, published.priority, subject, context, graph.reader)
    }

    /** The applied entry [id], as the step a chain fired into for [subject] in [context]. */
    fun <E : Entry> triggered(
        id: String,
        context: Context,
        subject: Protagonist = protagonist("alex"),
    ): Triggered<E> {
        val published = published(id)
        @Suppress("UNCHECKED_CAST")
        return Triggered(TriggeredEvent(published.id, published.entry as E, subject, context), graph.reader)
    }

    /**
     * A derive over the applied entry [id], read as a candidate in [context] through a tracked reader, so it reruns only
     * when a value it read changes. It stays observed until the test ends.
     */
    fun <E : Entry, T> derive(
        id: String,
        context: Context,
        read: (Candidate<E>) -> T,
    ): Derive<T> {
        val published = published(id)

        @Suppress("UNCHECKED_CAST")
        val derive =
            Derive { reads ->
                val reader = EntryValueReader(tracked(reads))
                read(Candidate(published.id, published.entry as E, published.priority, protagonist("alex"), context, reader))
            }
        graph.observe(derive)
        return derive
    }

    /** What [derive] gives at the applied publication. */
    fun <T> read(derive: Derive<T>): T = graph.read(derive)

    private fun published(id: String) = checkNotNull(content?.entry(ResourceId(id))) { "$id is not an applied entry." }
}

/** A tracked query over the engine graph that counts how often it ran. */
class Derive<T>(
    private val body: (QueryReads<EngineState>) -> T,
) : Query<EngineState, T> {
    private val counter = AtomicInteger()

    /** How often the derive ran. */
    val runs: Int get() = counter.get()

    context(reads: QueryReads<EngineState>)
    override fun compute(): T {
        counter.incrementAndGet()
        return body(reads)
    }
}
