package com.typewritermc.engine.stored

import com.typewritermc.elements.Entry
import com.typewritermc.events.StartsOnServer
import com.typewritermc.events.WhenServerOff
import com.typewritermc.identity.Engine
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.stored.Committed
import com.typewritermc.stored.EndStarts
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.TakeStarts
import com.typewritermc.stored.WaitingStart
import com.typewritermc.stored.WaitingStarts
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.update
import java.util.logging.Logger

/** Starts the links of an event for what happened, with why its changes were refused and what its links are given. */
internal typealias StartLinks = (WaitingStart) -> Unit

/**
 * Starts the links that belong to no server, those of [WaitingStarts], on this one when it is the first to take them.
 *
 * What waits already when this server first looks happened while it was off, and what comes later happened while it was
 * on. It takes a start first and says that it is over just before the links start. So a server that stops in between
 * finds its own start again, and none starts twice.
 */
internal class ServerStarts(
    private val engine: Engine,
    private val waiting: Flow<WaitingStarts>,
    private val submissions: Submissions,
    private val work: WorkSource,
    private val published: (ResourceIdentity<Entry>) -> Entry?,
) {
    private val served = MutableStateFlow<Map<ResourceIdentity<*>, StartLinks>>(emptyMap())

    /** From now on [start] starts the links of [event]. */
    fun serve(
        event: ResourceIdentity<*>,
        start: StartLinks,
    ) = served.update { it + (event to start) }

    fun leave(event: ResourceIdentity<*>) = served.update { it - event }

    /** Takes what waits for this server until cancelled. */
    suspend fun follow() {
        val over = mutableSetOf<String>()
        combine(seen(), served, ::Pair).conflate().collect { (seen, served) ->
            over.retainAll(seen.starts.mapTo(hashSetOf()) { it.id })
            val mine = seen.starts.filter { it.id !in over }.mapNotNull { seen.ours(it, served) }
            if (mine.isNotEmpty() && run(mine)) mine.mapTo(over) { it.start.id }
        }
    }

    private fun seen(): Flow<Seen> =
        flow {
            var missed: Set<String>? = null
            waiting.collect { (starts) ->
                val before = missed ?: starts.filter { it.server != engine }.mapTo(hashSetOf()) { it.id }.also { missed = it }
                emit(Seen(starts, before))
            }
        }

    /** What waits, and which of that was [missed] because this server was off. */
    private class Seen(
        val starts: List<WaitingStart>,
        val missed: Set<String>,
    )

    /** One [start] that this server may take, and how it starts the links. */
    private class Ours(
        val start: WaitingStart,
        val missed: Boolean,
        val links: StartLinks,
    )

    /** Null for a start that is another server's or that nobody runs, and for one whose event this server does not have yet. */
    private fun Seen.ours(
        start: WaitingStart,
        served: Map<ResourceIdentity<*>, StartLinks>,
    ): Ours? {
        val id = ResourceIdentity<Entry>(start.event, start.path)
        val event = published(id) as? StartsOnServer ?: return null
        val links = served[id] ?: return null
        val late = start.id in missed
        val takes =
            when (start.server) {
                null -> (event.server == null || event.server == engine) && (!late || event.whenOff == WhenServerOff.RunOnce)
                else -> start.server == engine
            }
        return if (takes) Ours(start, late, links) else null
    }

    /** Whether this server got [mine]. When it did not, another one took some of them, which the next look shows. */
    private suspend fun run(mine: List<Ours>): Boolean {
        val item = work.begin("links of a shared event", emptySet())
        try {
            val ids = mine.map { it.start.id }
            if (submissions.submit(TakeStarts(ids, engine)) != Committed) return false
            val ended = submissions.submit(EndStarts(ids))
            if (ended is Refused) {
                log.severe(
                    "The links of ${mine.map { it.start.event }} did not start, because their start could not be ended: ${ended.message}",
                )
                return true
            }
            val (late, prompt) = mine.partition { it.missed }
            (late.groupBy { it.start.event to it.start.path }.values.map { it.last() } + prompt).forEach { it.links(it.start) }
            return true
        } finally {
            item.end()
        }
    }

    private companion object {
        val log: Logger = Logger.getLogger(ServerStarts::class.java.name)
    }
}
