package com.typewritermc.engine.observation

import com.typewritermc.engine.live.Producers
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.ThisEngine
import com.typewritermc.events.Event
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.Because
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import java.util.concurrent.atomic.AtomicBoolean

/** What a watch of one live value shows. */
internal data class ObservedValue<T : Live>(
    val key: LiveKey<T>,
) : Query<EngineState, Observation<Mirrored<T>>> {
    @Suppress("UNCHECKED_CAST")
    context(reads: QueryReads<EngineState>)
    override fun compute(): Observation<Mirrored<T>> {
        val own = reads.read(OwnAnswerTo(key))?.told
        val (told, producer) =
            if (own != null && own != Told.Unproduced) {
                own to reads.read(ThisEngine).id
            } else {
                when (val elsewhere = reads.read(ElsewhereOf(Wanted.One(key)))) {
                    is Elsewhere.Told -> elsewhere.answer.told to elsewhere.answer.writer.engine
                    else -> return elsewhere.unavailable()
                }
            }
        return when (told) {
            is Told.Present -> Observation.Present(Mirrored(told.value as T, producer, told.since))
            else -> Observation.Absent(Because.Value)
        }
    }
}

/** What a watch of a query shows. */
internal data class ObservedValues<T : Live>(
    val query: LiveQuery<T>,
) : Query<EngineState, Observation<List<Mirrored<T>>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Observation<List<Mirrored<T>>> {
        val producers = reads.read(Producers)
        val shape = producers.shape(query.declaration)
        if (shape != null && !shape.canList(query)) return Observation.Unavailable(Observation.Reason.NOT_PORTABLE)
        val elsewhere =
            shape?.aboutSomebody != false && reads.read(Reaches) &&
                reads.read(RemoteEngines).values.any { query.declaration in it.values }
        if (!elsewhere && !producers.produces(query.declaration)) return Observation.Unavailable(Observation.Reason.NO_PRODUCER)
        if (elsewhere) {
            val mirrors = reads.read(MirrorsOf(Wanted.Every(query)))
            val engines = reads.read(RemoteEngines)
            val unreadable =
                mirrors == Mirrors.Unportable ||
                    (mirrors as? Mirrors.Rows)
                        ?.rows
                        ?.values
                        .orEmpty()
                        .any { it.told == Told.Unportable && it.writer.isKnownIn(engines) }
            if (unreadable) return Observation.Unavailable(Observation.Reason.NOT_PORTABLE)
        }
        return Observation.Present(reads.read(LiveAll(query)))
    }
}

/** Whether the source that has [wanted] now knows the watch [id]. Until it does, nothing it raises is for that watch. */
internal data class ObservedSource(
    val wanted: Wanted.Events,
    val id: String,
) : Query<EngineState, Observation<Unit>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Observation<Unit> =
        when (val elsewhere = reads.read(ElsewhereOf(wanted))) {
            is Elsewhere.Told -> {
                val following = elsewhere.answer.told as? Told.Following
                if (following != null && id in following.watches) Observation.Present(Unit) else Observation.Loading
            }

            Elsewhere.Unheld -> {
                Observation.Unavailable(Observation.Reason.NOT_HELD)
            }

            else -> {
                elsewhere.unavailable()
            }
        }
}

private fun Elsewhere.unavailable(): Observation.Unavailable =
    Observation.Unavailable(
        when (this) {
            Elsewhere.Unportable -> Observation.Reason.NOT_PORTABLE
            Elsewhere.Ambiguous -> Observation.Reason.AMBIGUOUS
            Elsewhere.Nobody, Elsewhere.Unheld, is Elsewhere.Told -> Observation.Reason.NO_PRODUCER
        },
    )

/** The occurrences that wait for the reader of one watch, [missed] each time one does not fit. */
internal class WatchInbox<E : Event>(
    private val missed: () -> Unit,
) : AutoCloseable {
    private val waiting = Channel<Observed<E>>(CAPACITY)
    private val closed = AtomicBoolean()

    fun offer(heard: Observed<E>) {
        if (!closed.get() && waiting.trySend(heard).isFailure && !closed.get()) missed()
    }

    val occurrences: Flow<Observed<E>> =
        flow {
            for (heard in waiting) {
                // One taken off the queue right before the close is not given either.
                if (closed.get()) return@flow
                emit(heard)
            }
        }

    override fun close() {
        closed.set(true)
        while (waiting.tryReceive().isSuccess) Unit
        waiting.close()
    }

    private companion object {
        const val CAPACITY = 256
    }
}
