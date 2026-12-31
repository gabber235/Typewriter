package com.typewritermc.engine.live

import com.typewritermc.discovery.runExtension
import com.typewritermc.engine.events.RunReads
import com.typewritermc.engine.events.subscriptions
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineStoredReads
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.LiveWriter
import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import com.typewritermc.stored.Because
import kotlinx.coroutines.CancellationException
import java.util.logging.Level
import java.util.logging.Logger

/**
 * Asks the writers of demanded live values what they hold now. What they say reaches the graph only through
 * [EngineGraph.writeLive].
 *
 * An event only marks its writers. They are asked at the end of the tick on the thread that ends it, so a writer runs
 * once per tick and key, however many events came, and sees what the tick left behind. The last event about a key
 * decides, whichever writer takes it. A key without a value yet is asked for whether or not an event came. A key
 * nothing reads is never written.
 *
 * Only the thread that owns the players calls [due] and [missing], or one worker on an engine without ticks.
 */
internal class LiveWriters(
    private val graph: EngineGraph,
    private val producers: LiveProducers,
    private val aboutOf: (Event) -> EventAbout,
) {
    private val demanded = DemandedKeys()
    private val occurrences = LinkedHashMap<OccurrenceKey, Occurrence>()

    /** The writers whose last run failed, so one that fails every tick is reported once. */
    private val failing = hashSetOf<LiveWriter<*>>()

    /** The writers that gave no value without saying whose. */
    private val unclear = hashSetOf<LiveWriter<*>>()
    private val reads = RunReads(EngineStoredReads(graph))

    /** Follows which live values something reads. Tells whether one was gained, which has no value yet. */
    fun demandChanged(
        opened: Set<InputKey<*, *>>,
        closed: Set<InputKey<*, *>>,
    ): Boolean {
        val gained = opened.filterIsInstance<LiveRow<*>>().map { it.key }
        demanded.changed(gained, closed.filterIsInstance<LiveRow<*>>().map { it.key })
        return gained.isNotEmpty()
    }

    /** Whether something reads a value of the live type [declaration]. */
    fun wants(declaration: String): Boolean = demanded.any(declaration)

    /** The keys of the live type [declaration] something reads. */
    fun demanded(declaration: String): List<LiveKey<*>> = demanded.of(declaration)

    /** Marks the writers that take [event], which was allowed. */
    fun occurred(event: Event): Boolean {
        val taking = producers.written.filter { it.takes(event) }
        if (taking.isEmpty()) return false
        val about = aboutOf(event)
        val arrivals = graph.state.arrivals.of(about.all)
        synchronized(occurrences) {
            taking.forEach { producer ->
                val key = OccurrenceKey(producer, about, event.takeUnless { producer.namesWholeKey })
                // Put back at the end: the last event decides the order, as it does the value.
                occurrences.remove(key)
                occurrences[key] = Occurrence(event, arrivals)
            }
        }
        return true
    }

    /**
     * What is due now: every key an event was about, and every key without a value. With [keep] the events stay for the
     * next call, for a key whose demand is still being found, and no key is asked twice for one event.
     */
    fun due(keep: Boolean): Sampling =
        Sampling(onlyMissing = false).also { sampling ->
            val marked = marked()
            sampling.run(marked)
            if (!keep) synchronized(occurrences) { marked.forEach { (key, event) -> if (!event.pending) occurrences.remove(key, event) } }
        }

    /** What the keys without a value hold now, for a reader that cannot wait for the tick to end. */
    fun missing(): Sampling = Sampling(onlyMissing = true).also { it.run(marked()) }

    private fun marked(): List<Pair<OccurrenceKey, Occurrence>> = synchronized(occurrences) { occurrences.map { it.toPair() } }

    /** One round of asking. A key gets at most one answer in it. */
    inner class Sampling(
        private val onlyMissing: Boolean,
    ) {
        private val state = graph.state
        private val rows = LinkedHashMap<LiveKey<*>, LiveSample>()

        /** Keys an event already decided, in an earlier round or this one, so an older event says nothing more. */
        private val decided = HashSet<LiveKey<*>>()

        /** The cancellation a writer raised. The caller raises it again once the other values were written. */
        var cancelled: CancellationException? = null
            private set

        val samples: Map<LiveKey<*>, LiveSample> get() = rows

        fun run(marked: List<Pair<OccurrenceKey, Occurrence>>) {
            marked.asReversed().forEach { (key, occurrence) -> ask(key, occurrence) }
            demanded.unwritten(state).filterNot { it in decided }.forEach(::first)
        }

        private fun ask(
            marked: OccurrenceKey,
            occurrence: Occurrence,
        ) {
            occurrence.pending = false
            // What someone did before they left says nothing about who came back.
            if (state.arrivals.of(marked.about.all) != occurrence.arrivals) return
            val ask = Ask(marked.producer, occurrence.event, marked.about)
            for (key in demanded.about(marked.producer.live, marked.about.all)) {
                if (key in occurrence.answered && key in state.live) decided += key
                if (key in decided || !state.arrivals.holds(key) || (onlyMissing && key in state.live)) continue
                follow(marked, occurrence, key, say(ask, key))
            }
        }

        private fun follow(
            marked: OccurrenceKey,
            occurrence: Occurrence,
            key: LiveKey<*>,
            said: Said,
        ) = when (said) {
            is Said.Answer -> {
                occurrence.answered += key
                put(key, said.answer)
            }

            // The event still decides once the writer can run. An event that only its value tells apart from others is
            // not kept, since nothing would ever replace it.
            Said.Pending -> {
                decided += key
                occurrence.pending = marked.event == null
            }

            Said.Nothing -> {
                Unit
            }
        }

        /** Asks the writers of [key] without their event. A key no writer can be asked about has no value. */
        private fun first(key: LiveKey<*>) {
            var pending = false
            for (producer in producers.writers(key.declaration)) {
                for (event in producer.firstEvents()) {
                    when (val said = say(Ask(producer, event, aboutOf(event)), key)) {
                        is Said.Answer -> return put(key, said.answer)
                        Said.Pending -> pending = true
                        Said.Nothing -> Unit
                    }
                }
            }
            if (!pending) put(key, LiveAnswer.Absent(Because.Tracking))
        }

        private fun put(
            key: LiveKey<*>,
            answer: LiveAnswer<*>,
        ) {
            decided += key
            rows[key] = LiveSample(answer, state.arrivals.of(key.identities.values))
        }

        private fun say(
            ask: Ask,
            key: LiveKey<*>,
        ): Said =
            try {
                ask.say(key)
            } catch (raised: CancellationException) {
                cancelled = cancelled ?: raised
                Said.Nothing
            }

        private fun Producer.firstEvents(): List<Event> =
            writer.subscription
                .subscriptions { state.content.entries(it) }
                .mapNotNull { (id, subscription) -> firstEvent(EventKey(null, id), subscription) }
    }

    /** One writer asked about one [event]. Runs with equal inputs are one run, so its answer serves every key asked for. */
    private inner class Ask(
        val producer: Producer,
        val event: Event,
        val about: EventAbout,
    ) {
        private val ran = HashMap<List<Any?>, Ran>()

        fun say(key: LiveKey<*>): Said {
            val held = key.identities.values.toSet()
            val contexts = producer.layout.contexts(about.subject, held, graph.state.engine, reads, event, about.roles)
            var pending = false
            for (context in contexts) {
                val inputs =
                    when (val answer = producer.inputs(context.values, event, graph.state.content)) {
                        is RuleAnswer.Ready -> answer.value
                        RuleAnswer.Pending -> null.also { pending = true }
                    } ?: continue
                val names = producer.names(key, inputs, about)
                if (names == Names.Another) continue
                answer(key, inputs, names)?.let { return Said.Answer(it) }
            }
            return if (pending) Said.Pending else Said.Nothing
        }

        private fun answer(
            key: LiveKey<*>,
            inputs: List<Any?>,
            names: Names,
        ): LiveAnswer<*>? =
            when (val ran = ran.getOrPut(inputs) { run(inputs) }) {
                is Ran.Wrote -> {
                    LiveAnswer.Present(ran.value).takeIf { ran.key == key }
                }

                Ran.WroteNothing -> {
                    if (names == Names.This) LiveAnswer.Absent(Because.Value) else null.also { unclear() }
                }

                Ran.Failed -> {
                    null
                }
            }

        @Suppress("UNCHECKED_CAST")
        private fun run(inputs: List<Any?>): Ran =
            runExtension({
                val value = (producer.writer as LiveWriter<Event>).write(event, inputs)
                failing -= producer.writer
                if (value == null) Ran.WroteNothing else Ran.Wrote((producer.live as LiveShape<Live>).key(value), value)
            }) { failure ->
                if (failing.add(producer.writer)) {
                    log.log(Level.WARNING, "The live writer $name failed; its values stay as they were.", failure)
                }
                Ran.Failed
            }

        private fun unclear() {
            if (!unclear.add(producer.writer)) return
            log.warning("The live writer $name gave no value, but its event and parameters do not say whose, so nothing changes.")
        }

        private val name get() = producer.writer::class.simpleName
    }

    /** The last event of one [OccurrenceKey], with when everyone it is about had come. */
    class Occurrence(
        val event: Event,
        val arrivals: List<Long?>,
    ) {
        /** The keys this event already gave a value, while it is kept for keys whose demand comes later. */
        val answered = HashSet<LiveKey<*>>()

        /** Whether the writer could not run for a key yet. */
        var pending = false
    }

    /** One writer and who its event is about. The next such event replaces it, unless only the [event] says which key it means. */
    data class OccurrenceKey(
        val producer: Producer,
        val about: EventAbout,
        val event: Event?,
    )

    private sealed interface Said {
        class Answer(
            val answer: LiveAnswer<*>,
        ) : Said

        data object Pending : Said

        data object Nothing : Said
    }

    private sealed interface Ran {
        class Wrote(
            val key: LiveKey<*>,
            val value: Live,
        ) : Ran

        data object WroteNothing : Ran

        data object Failed : Ran
    }

    private companion object {
        val log: Logger = Logger.getLogger(LiveWriters::class.java.name)
    }
}
