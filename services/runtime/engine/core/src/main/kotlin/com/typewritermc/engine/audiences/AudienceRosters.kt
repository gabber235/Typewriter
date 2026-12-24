package com.typewritermc.engine.audiences

import com.typewritermc.engine.events.AppliesTo
import com.typewritermc.engine.live.ComputedLive
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.values.AppliedContent
import com.typewritermc.engine.values.ConnectedSince
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.NotLoaded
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
import kotlin.time.toKotlinInstant

/** Who is in the audience entry [node], the longest there first. Every published audience has a value, also an empty one. */
@TypewriterType(id = "01b2c4a1-6e10-7c35-9a41-5d0f4be27a07")
data class Members(
    @Key val node: ResourceIdentity<AudienceEntry>,
    val value: List<AudienceMember>,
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

/** Who can take a place in [node], as [AudienceContext.considered] says. */
internal data class Considered(
    val node: ResourceIdentity<AudienceEntry>,
) : Query<EngineState, List<AudienceMember>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<AudienceMember> {
        val parents = reads.read(AudienceParents)[node] ?: return reads.read(Players).filter { reads.read(AppliesTo(node, it.protagonist)) }
        // Sorted before they are told apart, so whoever is in several parents counts from the first they entered.
        return parents
            .flatMap { reads.read(Inside(it)) }
            .sortedWith(LONGEST_FIRST)
            .distinctBy { it.protagonist }
            .filter { reads.read(AppliesTo(node, it.protagonist)) }
    }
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

/** The players in [node], the longest there first. */
private data class Inside(
    val node: ResourceIdentity<AudienceEntry>,
) : Query<EngineState, List<AudienceMember>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<AudienceMember> =
        reads
            .read(Players)
            .filter { reads.read(LiveValue(InAudienceKey(it.protagonist, node))) is LiveAnswer.Present }
            .map { it.copy(since = reads.read(MemberSince(it.protagonist, node)).toKotlinInstant()) }
            .sortedWith(LONGEST_FIRST)
}

/** Everyone in the game with when their session began, the earliest first. */
private data object Players : Query<EngineState, List<AudienceMember>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<AudienceMember> =
        reads
            .read(ConnectedSince)
            .filterKeys { it.protagonist.principal.kind != PrincipalId.USER }
            .map { (session, connection) ->
                // Another engine may have begun the session. Until the first write tells, nobody knows whose turn it is.
                val since = connection.since ?: throw NotLoaded("Since when ${session.protagonist.principal} is connected")
                AudienceMember(session.protagonist, since.toKotlinInstant(), here = true)
            }.sortedWith(LONGEST_FIRST)
            .distinctBy { it.protagonist }
}

/** Equal times keep one order on every engine, so the first few are the same everywhere. */
private val LONGEST_FIRST = compareBy<AudienceMember>({ it.since }, { it.protagonist.principal.toString() })
