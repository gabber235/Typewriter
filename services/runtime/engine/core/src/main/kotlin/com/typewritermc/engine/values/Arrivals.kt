package com.typewritermc.engine.values

import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.live.LiveKey

/**
 * Who a live value here can be about: this engine, each session it claims and the protagonist of each, with a number for
 * when they came. Someone who leaves and returns gets another number, also when nothing looked in between, so what was
 * said of them before never counts for who is here now.
 */
class Arrivals private constructor(
    private val engine: Engine,
    private val at: Map<Identity, Long>,
) {
    constructor(engine: Engine) : this(engine, mapOf(engine to 0L))

    /** The sessions and protagonists here. */
    val held: Set<Identity> = at.keys - engine

    operator fun get(identity: Identity): Long? = at[identity]

    /** Whether [identity] can have a value now. Content always can. */
    fun holds(identity: Identity): Boolean =
        when (identity) {
            is Protagonist, is Session, is Engine -> identity in at
            else -> true
        }

    fun holds(key: LiveKey<*>): Boolean = key.identities.values.all(::holds)

    /** When each of [identities] came; null for one that never comes or goes, or is not here. */
    fun of(identities: Collection<Identity>): List<Long?> = identities.map(at::get)

    /** The arrivals once the claims went from [before] to [after]. Whoever was not here, or whose claim is new, came [now]. */
    fun after(
        before: Map<Session, SessionClaim>,
        after: Map<Session, SessionClaim>,
        now: Long,
    ): Arrivals {
        val next = LinkedHashMap<Identity, Long>()
        next[engine] = at.getValue(engine)
        after.forEach { (session, claim) ->
            // A lease can expire and restart while the original connection time stays the same.
            val stayed = before[session]?.id == claim.id
            next[session] = if (stayed) at.getValue(session) else now
            if (stayed) next[session.protagonist] = at.getValue(session.protagonist) else next.putIfAbsent(session.protagonist, now)
        }
        return Arrivals(engine, next)
    }

    /** Everyone whose arrival differs in [other]. */
    fun changed(other: Arrivals): Set<Identity> = (at.keys + other.at.keys).filterTo(linkedSetOf()) { at[it] != other.at[it] }
}

/** When [identity] came to this engine, or null while it is not here. */
internal data class Arrival(
    val identity: Identity,
) : InputKey<EngineState, Long?> {
    override fun read(environment: EngineState): Long? = environment.arrivals[identity]
}
