package com.typewritermc.engine.delivery

import com.typewritermc.engine.events.ChainSeed
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.EventOrigin
import com.typewritermc.engine.events.PublishedChains
import com.typewritermc.engine.events.Seen
import com.typewritermc.engine.events.givenFrom
import com.typewritermc.engine.events.keptType
import com.typewritermc.engine.events.seen
import com.typewritermc.engine.evidence.toWire
import com.typewritermc.events.Context
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.evidence.ChainRoot
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.StoredCodec
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import skirout.editor.v1.event.ChainStep
import skirout.editor.v1.event.ChainValue
import skirout.editor.v1.event.EntryValues

/** What a chain brings along to its next step: the [context] it arrives with, whose values are those of [published]. */
internal class Arriving(
    val context: Context,
    val published: EngineContent,
)

/** A step of a chain that came from another engine, with what the chain [brought] along. */
internal class ArrivedStep(
    val event: TriggeredEvent<*>,
    val brought: Context,
)

/**
 * Takes a step of a chain from one engine to another. The values of the chain and what it draws its chances from go
 * along. The records of the event it began with do not: a step reads that event only as what an entry gave.
 */
internal class StepCodec(
    private val codec: StoredCodec,
) {
    /** The step [event] with what it is [arriving] with. What its publication no longer declares stays behind. */
    fun encode(
        event: TriggeredEvent<*>,
        arriving: Arriving,
    ): ChainStep {
        val chains = arriving.published.chainsOrFail()
        val context = arriving.context
        val seed = checkNotNull(context.get(ChainSeed::class)) { "A step has the seed of its chain." }

        fun Map<ResourceIdentity<*>, Map<String, Any>>.toWire() =
            map { (entry, values) ->
                EntryValues(
                    entry = codec.encode(entry as Identity),
                    values =
                        values.mapNotNull { (name, value) ->
                            chains
                                .portable(entry, name, value, arriving.published.keptType(entry, name))
                                ?.let { ChainValue(name = name, value = it) }
                        },
                )
            }
        return ChainStep(
            entry = codec.encode(event.resource as Identity),
            subject = codec.encode(checkNotNull(event.identity) { "A step goes to another engine for the player it holds." }),
            outputs = context.outputs.toWire(),
            filled = context.filled.toWire(),
            chainSeed = seed.chain,
            stepSeed = seed.step,
            seen = context.seen,
            root = context.get(ChainRoot::class)?.toWire(),
        )
    }

    /**
     * The step [occurrence] is, or null when [published] does not hold its entry. What it brings along came from an
     * engine the delivery does not prove, so none is named for it. A value of a type that [published] does not have stays
     * behind, since nothing in it reads that. Any other that cannot be read throws.
     */
    fun decode(
        step: ChainStep,
        occurrence: OccurrenceId,
        published: EngineContent,
    ): ArrivedStep? {
        val entry = published.entry(entryOf(codec.identity(step.entry))) ?: return null
        val chains = published.chainsOrFail()
        val start =
            Context.EMPTY
                .with(occurrence)
                .with(ChainSeed(step.chainSeed, step.stepSeed))
                .with(Seen(step.seen))
                .let { context -> step.root?.let { context.with(ChainRoot(it.entry.toResourceId(), it.event, it.declaration)) } ?: context }
        val given =
            step.outputs.fold(start) { context, of ->
                val producer = entryOf(codec.identity(of.entry))
                context.producing(producer, of.read(chains)).givenFrom(producer, EventOrigin(null))
            }
        val brought = step.filled.fold(given) { context, of -> context.arrivingAt(entryOf(codec.identity(of.entry)), of.read(chains)) }
        return ArrivedStep(TriggeredEvent(entry.id, entry.entry, codec.identity(step.subject)), brought)
    }

    private fun EntryValues.read(chains: PublishedChains): Map<String, Any> =
        values.filter { chains.knows(it.value) }.associate { it.name to chains.native(it.value) }

    private fun entryOf(identity: Identity): ResourceIdentity<*> =
        requireNotNull(identity as? ResourceIdentity<*>) { "A chain passes entries only." }

    private fun EngineContent.chainsOrFail() = checkNotNull(chains) { "Only a publication has chains." }
}
