package com.typewritermc.stored

import com.typewritermc.identity.Engine
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Instant

/**
 * The [starts] of events that belong to no server, such as a moment of a schedule or a change of a variable everyone
 * shares. The realm adds one together with what the event changed. One server takes it with [takeStarts], says with
 * [endStarts] that it starts the links now, and then does.
 */
@TypewriterType(id = "9221ed3725934ba69d619a4667a60b4a")
data class WaitingStarts(
    val starts: List<WaitingStart>,
) : Stored {
    /**
     * These with [start] added, and only of events that are still [published]. An earlier start of the same event that
     * waited longer than a server that is on ever takes makes way: it was missed, and several missed ones count as one.
     */
    fun with(
        start: WaitingStart,
        published: (ResourceId) -> Boolean,
    ): WaitingStarts =
        WaitingStarts(starts.filter { published(it.event) && (it.event != start.event || start.at - it.at <= TAKEN_WITHIN) } + start)

    companion object {
        val NONE = WaitingStarts(emptyList())
        private val TAKEN_WITHIN = 1.minutes
    }
}

/**
 * The links of [event] still have to start for what happened [at] a time: its refused links with the reason when its
 * changes were [refused]. The [server] that took it has not said yet that it starts them. The links give [given] on, each
 * value by its name as the text of a portable one. One that is empty is left out.
 */
@TypewriterType(id = "13a66ee760264dfba6fde8f5fd71416c")
data class WaitingStart(
    val id: String,
    val event: ResourceId,
    val at: Instant,
    val refused: String? = null,
    val server: Engine? = null,
    val given: Map<String, String> = emptyMap(),
)

/** Gives the starts [ids] to [server]. It refuses them all when another server has one of them, or one is gone. */
@Transaction
context(tx: GuardedTransaction)
fun takeStarts(
    ids: List<String>,
    server: Engine,
) {
    val starts = tx.read(waitingStarts())?.starts.orEmpty()
    val free = starts.filter { it.server == null || it.server == server }.map { it.id }
    tx.require(free.containsAll(ids), "Another server has this")
    tx.set(waitingStarts(), WaitingStarts(starts.map { if (it.id in ids) it.copy(server = server) else it }))
}

/** Forgets the starts [ids], because the server that took them starts their links now. */
@Transaction
context(tx: WriteContext)
fun endStarts(ids: List<String>) {
    val starts = tx.read(waitingStarts())?.starts.orEmpty()
    tx.set(waitingStarts(), WaitingStarts(starts.filter { it.id !in ids }))
}
