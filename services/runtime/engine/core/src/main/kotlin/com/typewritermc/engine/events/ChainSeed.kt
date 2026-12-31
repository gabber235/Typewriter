package com.typewritermc.engine.events

import com.typewritermc.events.Context
import com.typewritermc.events.Event
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.Triggered
import com.typewritermc.evidence.ChainRoot
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.formula.stableId
import com.typewritermc.formula.stableRandom
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.StoredSubscription
import kotlin.random.Random

/**
 * What a chain rolls from, as its [Context] carries it. [chain] stays the same along the chain, so a field gives the same
 * however often the chain passes it. [step] is another one for every start, so an entry that draws for itself draws anew
 * when the chain comes back to it.
 */
internal data class ChainSeed(
    val chain: String,
    val step: String = chain,
) {
    /** The seed of the start of [target]. Each start after the first of one link is a chain of its own from there. */
    fun into(
        target: ResourceIdentity<*>,
        repeat: Int,
    ): ChainSeed {
        val next = stableId(step, target.toString(), repeat.toString())
        return ChainSeed(if (repeat == 0) chain else next, next)
    }

    /** The seed of the chain where it goes on for [player] instead of whom it ran for. */
    fun about(player: Identity) = ChainSeed(stableId(chain, player.toString()), stableId(step, player.toString()))

    companion object {
        /** The seed of the chain that [entry] starts for [subject], or for nobody, because of [occurrence]. */
        fun of(
            occurrence: OccurrenceId,
            entry: ResourceIdentity<*>,
            subject: Identity?,
        ) = ChainSeed(stableId(occurrence.seed, entry.toString(), subject?.toString().orEmpty()))
    }
}

/**
 * The last [change] of the realm a chain has seen, as its [Context] carries it from one server to the next. It covers all
 * the chain stored before it left the last one.
 */
internal data class Seen(
    val change: Long,
)

internal val Context.seen: Long get() = get(Seen::class)?.change ?: 0

/** What this carries apart from what began it, what it rolls from and has seen. Starts that carry the same are equal, whichever event each came from. */
internal val Context.carried: Any
    get() =
        listOf(
            all.filterNotTo(linkedSetOf<Any>()) {
                it is OccurrenceId || it is ChainSeed || it is ChainRoot || it is Seen
            },
            outputs,
            filled,
        )

/** The class of the value this event says has changed, or null for an event of another kind. */
internal val Event.declaration: String?
    get() = ((this as? SubscribedEvent<*>)?.subscription as? StoredSubscription)?.declaration

/** What begins a chain at [entry] by this event. */
internal fun Event.beginsAt(entry: ResourceIdentity<*>) = ChainRoot(entry.resource, this::class.java.name, declaration)

/**
 * What this step draws from: the same numbers for the same step of the same event, and others each time a chain starts
 * the entry again. Every call starts over, so draw everything a step needs from one.
 */
fun Triggered<*>.random(): Random =
    stableRandom(checkNotNull(context.get(ChainSeed::class)) { "Only a step a chain started can draw." }.step)

/** What the event with this id rolls from: the same on every engine it reaches, and another one for every event. */
internal val OccurrenceId.seed: String
    get() =
        when (val from = source) {
            is OccurrenceSource.Service -> stableId("service", from.id, run, id)
            OccurrenceSource.RealmHost -> stableId("realm", run, id)
        }
