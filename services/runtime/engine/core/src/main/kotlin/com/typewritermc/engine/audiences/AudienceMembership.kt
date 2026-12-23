package com.typewritermc.engine.audiences

import com.typewritermc.authoring.append
import com.typewritermc.authoring.of
import com.typewritermc.engine.events.AppliesTo
import com.typewritermc.engine.events.EntriesOf
import com.typewritermc.engine.events.fire
import com.typewritermc.engine.live.ComputedLive
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.values.AppliedContent
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.FormulaReadException
import com.typewritermc.engine.values.MayBeSlow
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.answerOf
import com.typewritermc.engine.values.bindingOf
import com.typewritermc.engine.values.valueAt
import com.typewritermc.events.Candidate
import com.typewritermc.events.Rule
import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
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
import com.typewritermc.types.toValueAny
import skirout.editor.v1.type_catalog.ValueLocation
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
}

private data class Membership(
    val protagonist: Protagonist,
    val node: ResourceIdentity<AudienceEntry>,
) : Query<EngineState, LiveAnswer<InAudience>>,
    MayBeSlow {
    context(reads: QueryReads<EngineState>)
    override fun compute(): LiveAnswer<InAudience> {
        val entry = reads.read(AppliedContent).entry(node)?.entry as? AudienceEntry ?: return LiveAnswer.Absent(Because.Tracking)
        if (!reads.read(AppliesTo(node, protagonist))) return LiveAnswer.Absent(Because.Value)
        outsideParents()?.let { return LiveAnswer.Absent(it) }
        val absent = if (entry is FormulaAudienceEntry) unmet() else null
        return absent?.let { LiveAnswer.Absent(it) } ?: LiveAnswer.Present(InAudience(protagonist, node))
    }

    /** Why no parent holds the protagonist, or null for a root and while one does. One real leave makes it a real leave. */
    context(reads: QueryReads<EngineState>)
    private fun outsideParents(): Because? {
        val parents = reads.read(AudienceParents)[node] ?: return null
        val answers = parents.map { parent -> answerOf { reads.read(LiveValue(InAudienceKey(protagonist, parent))) } }
        val known = answers.filterIsInstance<RuleAnswer.Ready<LiveAnswer<InAudience>>>().map { it.value }
        if (known.any { it is LiveAnswer.Present }) return null
        if (known.size < answers.size) throw NotLoaded("The parents of ${node.resource.value}")
        return if (known.any { it == LiveAnswer.Absent(Because.Value) }) Because.Value else Because.Tracking
    }

    /** Why the criterion does not hold, or null while it does. */
    context(reads: QueryReads<EngineState>)
    private fun unmet(): Because? {
        val at = ValueLocation.of(node.resource.toSkir()).append(FormulaAudienceEntryFields.criterion.path)
        return try {
            val holds =
                valueAt(at, reads, "the audience ${node.resource.value}") { parameter, environment ->
                    if (parameter.name != PROTAGONIST) throw FormulaReadException("An audience does not have ${parameter.name}.")
                    bindingOf(parameter.type).toValueAny(protagonist, environment)
                } as Boolean?
            Because.Value.takeUnless { holds == true }
        } catch (failure: FormulaReadException) {
            val missing = failure.reason as? FormulaFailure.NoValue
            if (missing == null) log.log(Level.WARNING, "The audience ${node.resource.value} holds nobody: ${failure.message}", failure)
            missing?.because ?: Because.Value
        }
    }

    private companion object {
        const val PROTAGONIST = "protagonist"
        val log: Logger = Logger.getLogger(AudienceMembership::class.java.name)
    }
}

/** The entries that name each audience entry as a child. A root is not in it. */
private data object AudienceParents : Query<EngineState, Map<ResourceIdentity<*>, List<ResourceIdentity<AudienceEntry>>>> {
    @Suppress("UNCHECKED_CAST")
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<ResourceIdentity<*>, List<ResourceIdentity<AudienceEntry>>> =
        reads
            .read(EntriesOf(AudienceEntry::class, null))
            .flatMap { parent ->
                (parent.entry as AudienceEntry).children.map { child ->
                    ResourceIdentity<AudienceEntry>(child.target) to parent.id as ResourceIdentity<AudienceEntry>
                }
            }.groupBy({ it.first }, { it.second })
}

@Rule
suspend fun Added<InAudience>.enter(entry: Candidate<TriggerAudienceEntry>) {
    if (because == Because.Value || entry.fireOnJoin()) entry.onEnter().fire(entry.context, entry.subject)
}

@Rule
suspend fun Removed<InAudience>.leave(entry: Candidate<TriggerAudienceEntry>) {
    if (because == Because.Value) entry.onExit().fire(entry.context, entry.subject)
}
