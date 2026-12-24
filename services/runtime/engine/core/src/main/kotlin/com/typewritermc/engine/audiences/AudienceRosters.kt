package com.typewritermc.engine.audiences

import com.typewritermc.engine.events.AppliesTo
import com.typewritermc.engine.live.ComputedLive
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.observation.LiveAll
import com.typewritermc.engine.observation.LiveQuery
import com.typewritermc.engine.values.AppliedContent
import com.typewritermc.engine.values.ConnectedSince
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.ThisEngine
import com.typewritermc.engine.values.bindingOf
import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.FormulaCall
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.live.exists
import com.typewritermc.stored.Because
import com.typewritermc.stored.Key
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.toValueAny
import skirout.editor.v1.type_catalog.TypeUse
import java.time.Instant
import kotlin.time.toKotlinInstant

/** Who is in the audience entry [node], the longest there first. Every published audience has a value, also an empty one. */
@TypewriterType(id = "01b2c4a1-6e10-7c35-9a41-5d0f4be27a07")
data class Members(
    @Key val node: ResourceIdentity<AudienceEntry>,
    val value: List<AudienceMember>,
) : Live

/**
 * That [protagonist] can take a place in the audience entry [node], as [AudienceContext.considered] says. The engine they
 * are on tells it, since only that one knows what their book and its audiences say of them.
 */
@TypewriterType(id = "01b2c4a1-6e10-7c35-9a41-5d0f4be27a08")
data class MayEnter(
    @Key val protagonist: Protagonist,
    @Key val node: ResourceIdentity<AudienceEntry>,
) : Live

@TypewriterFormulaProvider
object AudienceFormulas {
    /** Whether [protagonist] is in this audience. It reads that one membership, so it demands nobody else's. */
    context(call: FormulaCall)
    fun Ref<ContentReferences.Source, AudienceEntry>.contains(protagonist: Protagonist): Boolean =
        call.exists(InAudienceKey(protagonist, ResourceIdentity(target)))
}

/** Who is in an audience is put together from the membership of everyone. */
class AudienceRosters : ComputedLive<Members> {
    override val declaration: String = MembersLiveShape().declaration

    @Suppress("UNCHECKED_CAST")
    override fun query(key: LiveKey<Members>): Query<EngineState, LiveAnswer<Members>> =
        Roster(key.identities.getValue("node") as ResourceIdentity<AudienceEntry>)
}

private data class Roster(
    val node: ResourceIdentity<AudienceEntry>,
) : Query<EngineState, LiveAnswer<Members>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): LiveAnswer<Members> {
        if (reads.read(AppliedContent).entry(node)?.entry !is AudienceEntry) return LiveAnswer.Absent(Because.Tracking)
        return LiveAnswer.Present(Members(node, reads.read(Inside(node))))
    }
}

/** Who can take a place in an audience, and since when that counts. */
class AudiencePlaces : ComputedLive<MayEnter> {
    override val declaration: String = MayEnterLiveShape().declaration

    override fun query(key: LiveKey<MayEnter>): Query<EngineState, LiveAnswer<MayEnter>> = PlaceAnswer(placeOf(key))

    override fun since(key: LiveKey<MayEnter>): Query<EngineState, Instant> = PlaceSince(placeOf(key))

    @Suppress("UNCHECKED_CAST")
    private fun placeOf(key: LiveKey<MayEnter>) =
        Place(
            key.identities.getValue("protagonist") as Protagonist,
            key.identities.getValue("node") as ResourceIdentity<AudienceEntry>,
        )
}

private data class PlaceAnswer(
    val place: Place,
) : Query<EngineState, LiveAnswer<MayEnter>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): LiveAnswer<MayEnter> =
        if (reads.read(place) == null) LiveAnswer.Absent(Because.Value) else LiveAnswer.Present(MayEnter(place.protagonist, place.node))
}

private data class PlaceSince(
    val place: Place,
) : Query<EngineState, Instant> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Instant = reads.read(place) ?: throw NotLoaded("Since when ${place.protagonist.principal} can take a place")
}

/**
 * Since when [protagonist] here counts for a place in [node]: at a root since their session began, below it since they
 * entered the first of its parents they are in. Null when they can take none, as a panel user never can.
 */
private data class Place(
    val protagonist: Protagonist,
    val node: ResourceIdentity<AudienceEntry>,
) : Query<EngineState, Instant?> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Instant? {
        if (!protagonist.plays || !reads.read(AppliesTo(node, protagonist))) return null
        val parents = reads.read(AudienceParents)[node] ?: return sessionBegan()
        return parents
            .filter { reads.read(LiveValue(InAudienceKey(protagonist, it))) is LiveAnswer.Present }
            .minOfOrNull { reads.read(MemberSince(protagonist, it)) }
    }

    context(reads: QueryReads<EngineState>)
    private fun sessionBegan(): Instant? =
        reads
            .read(ConnectedSince)
            .filterKeys { it.protagonist == protagonist }
            .values
            // Another engine may have begun the session. Until the first write tells, nobody knows whose turn it is.
            .minOfOrNull { it.since ?: throw NotLoaded("Since when ${protagonist.principal} is connected") }
}

/** Who on the network can take a place in [node], as [AudienceContext.considered] says. */
internal data class Considered(
    val node: ResourceIdentity<AudienceEntry>,
) : Query<EngineState, List<AudienceMember>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<AudienceMember> = everyone(MayEnterLiveShape().declaration, node) { value: MayEnter -> value.protagonist }
}

/**
 * [Considered] as a formula takes it, made once for everyone the criterion of [node] is asked about. Each of their
 * answers is kept by what it read, so this list is compared and hashed for each of them.
 */
internal data class ConsideredValue(
    val node: ResourceIdentity<AudienceEntry>,
    val type: TypeUse,
) : Query<EngineState, List<Any?>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<Any?> =
        HashedOnce(bindingOf(type).toValueAny(reads.read(Considered(node)), SourceEvaluationEnvironment(reads)) as List<*>)
}

/** [items], whose hash is worked out once however many keys hold them. */
private class HashedOnce(
    private val items: List<Any?>,
) : List<Any?> by items {
    private val hash by lazy(LazyThreadSafetyMode.PUBLICATION) { items.hashCode() }

    override fun hashCode(): Int = hash

    override fun equals(other: Any?): Boolean = this === other || items == other

    override fun toString(): String = items.toString()
}

/** The players of the network in [node], the longest there first. */
private data class Inside(
    val node: ResourceIdentity<AudienceEntry>,
) : Query<EngineState, List<AudienceMember>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<AudienceMember> =
        everyone(InAudienceLiveShape().declaration, node) { value: InAudience -> value.protagonist }.filter { it.protagonist.plays }
}

/**
 * Whom the values of the type [declaration] about [node] are about, on every engine. They come in the one order all
 * engines read them in, and only here is it known who is on this engine.
 */
context(reads: QueryReads<EngineState>)
private fun <T : Live> everyone(
    declaration: String,
    node: ResourceIdentity<AudienceEntry>,
    who: (T) -> Protagonist,
): List<AudienceMember> {
    val here = reads.read(ThisEngine).id
    return reads
        .read(LiveAll(LiveQuery<T>(declaration, mapOf("node" to node))))
        .map { AudienceMember(who(it.value), it.since.toKotlinInstant(), here = it.producer == here) }
}

/** Whether they are in the game: a panel user takes no place. */
private val Protagonist.plays: Boolean get() = principal.kind != PrincipalId.USER
