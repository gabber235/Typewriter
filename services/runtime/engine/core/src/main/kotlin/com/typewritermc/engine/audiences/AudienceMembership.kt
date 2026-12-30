package com.typewritermc.engine.audiences

import com.typewritermc.authoring.append
import com.typewritermc.authoring.of
import com.typewritermc.engine.events.AppliesTo
import com.typewritermc.engine.events.EntriesOf
import com.typewritermc.engine.events.fire
import com.typewritermc.engine.events.protagonistOutput
import com.typewritermc.engine.live.ComputedLive
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.values.AppliedContent
import com.typewritermc.engine.values.Arrival
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.FormulaReadException
import com.typewritermc.engine.values.MayBeSlow
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.answerOf
import com.typewritermc.engine.values.askedOf
import com.typewritermc.engine.values.player
import com.typewritermc.engine.values.valueAt
import com.typewritermc.events.Candidate
import com.typewritermc.events.Rule
import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.chain.identity
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.UntrackedEnvironment
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.Added
import com.typewritermc.stored.Because
import com.typewritermc.stored.Key
import com.typewritermc.stored.Removed
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.toSkir
import skirout.editor.v1.type_catalog.ValueLocation
import java.time.Instant
import java.util.logging.Level
import java.util.logging.Logger

/** That [protagonist] is inside the audience entry [node]. It has a value only while that is so. */
@TypewriterType(id = "01b2c4a1-6e10-7c35-9a41-5d0f4be27a05")
data class InAudience(
    @Key val protagonist: Protagonist,
    @Key val node: ResourceIdentity<AudienceEntry>,
) : Live

/** Membership is worked out per protagonist and entry, only for entries something reads. */
class AudienceMembership : ComputedLive<InAudience> {
    override val declaration: String = InAudienceLiveShape().declaration

    @Suppress("UNCHECKED_CAST")
    override fun query(key: LiveKey<InAudience>): Query<EngineState, LiveAnswer<InAudience>> =
        Membership(
            key.identities.getValue("protagonist") as Protagonist,
            key.identities.getValue("node") as ResourceIdentity<AudienceEntry>,
        )

    @Suppress("UNCHECKED_CAST")
    override fun since(key: LiveKey<InAudience>): Query<EngineState, Instant> =
        MemberSince(
            key.identities.getValue("protagonist") as Protagonist,
            key.identities.getValue("node") as ResourceIdentity<AudienceEntry>,
        )
}

/** The criterion's name for who can take a place. */
private const val CONSIDERED = "considered"

/**
 * Since when [protagonist] is in [node]: when this engine first saw them in it, without having seen them leave since. It
 * holds only while they are in it.
 */
internal data class MemberSince(
    val protagonist: Protagonist,
    val node: ResourceIdentity<AudienceEntry>,
) : Query<EngineState, Instant> {
    @OptIn(UntrackedEnvironment::class)
    context(reads: QueryReads<EngineState>)
    override fun compute(): Instant {
        val key = InAudienceKey(protagonist, node)
        // What the memory says changes only with these three. An audience taken away and put back can give the same answer.
        reads.read(AppliedContent)
        reads.read(LiveValue(key))
        val arrival = reads.read(Arrival(protagonist))
        return reads.environment.stays.since(key, listOf(arrival))
            ?: throw NotLoaded("Since when ${protagonist.principal} is in ${node.resource.value}")
    }
}

private data class Membership(
    val protagonist: Protagonist,
    val node: ResourceIdentity<AudienceEntry>,
) : Query<EngineState, LiveAnswer<InAudience>>,
    MayBeSlow {
    context(reads: QueryReads<EngineState>)
    override fun compute(): LiveAnswer<InAudience> {
        val answer = answer()
        remember(answer)
        return answer
    }

    /** Whoever works the membership out is the one who sees somebody enter or leave. Only a real leave ends a stay. */
    @OptIn(UntrackedEnvironment::class)
    context(reads: QueryReads<EngineState>)
    private fun remember(answer: LiveAnswer<InAudience>) {
        val key = InAudienceKey(protagonist, node)
        val arrival = reads.read(Arrival(protagonist))
        val state = reads.environment
        when (answer) {
            is LiveAnswer.Present -> state.stays.holds(key, listOf(arrival), state.moment)
            is LiveAnswer.Absent -> if (answer.because == Because.Value) state.stays.ends(key, state.moment)
        }
    }

    context(reads: QueryReads<EngineState>)
    private fun answer(): LiveAnswer<InAudience> {
        val entry = reads.read(AppliedContent).entry(node)?.entry as? AudienceEntry ?: return LiveAnswer.Absent(Because.Tracking)
        if (!reads.read(AppliesTo(node, protagonist))) return LiveAnswer.Absent(Because.Value)
        outsideParents(protagonist, node)?.let { return LiveAnswer.Absent(it) }
        val absent = if (entry is FormulaAudienceEntry) unmet() else null
        return absent?.let { LiveAnswer.Absent(it) } ?: LiveAnswer.Present(InAudience(protagonist, node))
    }

    /** Why the criterion does not hold, or null while it does. */
    context(reads: QueryReads<EngineState>)
    private fun unmet(): Because? {
        val at = ValueLocation.of(node.resource.toSkir()).append(FormulaAudienceEntryFields.criterion.path)
        return try {
            val owner = "the audience ${node.resource.value}"
            val holds =
                valueAt(
                    at,
                    reads,
                    owner,
                    node.path,
                    contextOf =
                        askedOf(protagonist, owner) {
                            if (it.name == CONSIDERED) reads.read(ConsideredValue(node, it.type)) else null
                        },
                ) as Boolean?
            Because.Value.takeUnless { holds == true }
        } catch (failure: FormulaReadException) {
            val missing = failure.reason as? FormulaFailure.NoValue
            if (missing == null) log.log(Level.WARNING, "The audience ${node.resource.value} holds nobody: ${failure.message}", failure)
            missing?.because ?: Because.Value
        }
    }

    private companion object {
        val log: Logger = Logger.getLogger(AudienceMembership::class.java.name)
    }
}

/** Why no parent of [node] holds [protagonist], or null without parents and while one does. One real leave makes it a real leave. */
context(reads: QueryReads<EngineState>)
internal fun outsideParents(
    protagonist: Protagonist,
    node: ResourceIdentity<*>,
): Because? {
    val parents = reads.read(AudienceParents)[node] ?: return null
    val answers = parents.map { parent -> answerOf { reads.read(LiveValue(InAudienceKey(protagonist, parent))) } }
    val known = answers.filterIsInstance<RuleAnswer.Ready<LiveAnswer<InAudience>>>().map { it.value }
    if (known.any { it is LiveAnswer.Present }) return null
    if (known.size < answers.size) throw NotLoaded("The parents of ${node.resource.value}")
    return if (known.any { it == LiveAnswer.Absent(Because.Value) }) Because.Value else Because.Tracking
}

/**
 * The audiences that name each entry as a child. A root is not in it. One that hangs behind an outlet of a used book has the
 * parents of that outlet, and holds nobody while nothing in the book leads there.
 */
internal data object AudienceParents : Query<EngineState, Map<ResourceIdentity<*>, List<ResourceIdentity<AudienceEntry>>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<ResourceIdentity<*>, List<ResourceIdentity<AudienceEntry>>> {
        val links =
            reads
                .read(AppliedContent)
                .values
                ?.linksOf(AudienceTree.contract.id)
                .orEmpty()
        val into = links.groupBy({ it.to.identity }, { it.holder.identity })
        val audiences = reads.read(EntriesOf(AudienceEntry::class, null)).mapTo(hashSetOf()) { it.id }

        // Every outlet passed leaves one more use, so this ends.
        @Suppress("UNCHECKED_CAST")
        fun above(entry: ResourceIdentity<*>): List<ResourceIdentity<AudienceEntry>> =
            into[entry].orEmpty().flatMap { if (it in audiences) listOf(it as ResourceIdentity<AudienceEntry>) else above(it) }
        return into.keys.associateWith(::above)
    }
}

@Rule
suspend fun Added<InAudience>.enter(entry: Candidate<TriggerAudienceEntry>) {
    if (because == Because.Value || entry.fireOnJoin()) entry.fire(entry.onEnter(), protagonistOutput.of(entry.player()))
}

@Rule
suspend fun Removed<InAudience>.leave(entry: Candidate<TriggerAudienceEntry>) {
    if (because == Because.Value) entry.fire(entry.onExit(), protagonistOutput.of(entry.player()))
}
