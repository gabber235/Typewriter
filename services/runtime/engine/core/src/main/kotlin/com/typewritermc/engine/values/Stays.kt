package com.typewritermc.engine.values

import com.typewritermc.identity.Identity
import com.typewritermc.live.LiveKey
import java.time.Instant
import java.util.concurrent.ConcurrentHashMap

/**
 * Since when this engine knows each value to hold without interruption: from when it first saw it, until it sees that it
 * no longer holds. It is kept while nothing reads the value, so a new reader changes nothing. An end nobody could see,
 * because nothing read the value then, is not known here either.
 *
 * Queries of several moments run side by side, so what an earlier [EngineState.moment] says never undoes a later one.
 */
class Stays internal constructor() {
    private val stays = ConcurrentHashMap<LiveKey<*>, Stay>()

    /** At [moment] the value of [key] holds, for whoever came at [arrivals]. */
    internal fun holds(
        key: LiveKey<*>,
        arrivals: List<Long?>,
        moment: Long,
    ) {
        stays.compute(key) { _, known ->
            when {
                known == null -> Stay(arrivals, Instant.now(), moment)
                moment < known.moment -> known
                known.ended || known.arrivals != arrivals -> Stay(arrivals, Instant.now(), moment)
                else -> known
            }
        }
    }

    /** At [moment] the value of [key] does not hold. */
    internal fun ends(
        key: LiveKey<*>,
        moment: Long,
    ) {
        stays.computeIfPresent(key) { _, known -> if (moment < known.moment) known else known.copy(moment = moment, ended = true) }
    }

    internal fun since(
        key: LiveKey<*>,
        arrivals: List<Long?>,
    ): Instant? = stays[key]?.takeIf { !it.ended && it.arrivals == arrivals }?.since

    /** Drops what is known of every value about one of [identities], which left or are no longer published. */
    internal fun forget(identities: Set<Identity>) {
        if (identities.isNotEmpty()) stays.keys.removeIf { key -> key.identities.values.any { it in identities } }
    }

    /** [moment] is when it began, or when it [ended]. */
    private data class Stay(
        val arrivals: List<Long?>,
        val since: Instant,
        val moment: Long,
        val ended: Boolean = false,
    )
}
