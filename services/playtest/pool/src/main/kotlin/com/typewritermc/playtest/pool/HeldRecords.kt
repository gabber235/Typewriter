package com.typewritermc.playtest.pool

/**
 * The records an attempt's players perceive, on their way to its session. Before the lease only each player's latest
 * record waits, since only what a player perceives once the attempt holds it counts, and the lease sends them. From
 * then on each record passes at once, except while the attempt's Paper restarts: what a player records before it is
 * in the world of the Paper booted again shows the killed one and is dropped, and every record from that join on
 * waits, in order, until the session heard the restart's answer. A restart's windows count from the last tick that
 * ended before the join, so each of those records may decide one.
 */
internal class HeldRecords<R> {
    private val latest = linkedMapOf<String, R>()
    private val sinceJoin = mutableListOf<R>()
    private val joinedAgain = mutableSetOf<String>()
    private var leased = false
    private var restarting = false

    /** [player] perceived [record]; returns what reaches the session now. */
    fun perceived(
        player: String,
        record: R,
    ): List<R> {
        if (leased && !restarting) return listOf(record)
        if (restarting && player in joinedAgain) sinceJoin += record else latest[player] = record
        return listOf()
    }

    /** The attempt holds its lease: each player's latest record reaches the session, and later ones pass at once. */
    fun leased(): List<R> {
        leased = true
        return latest.values.toList().also { latest.clear() }
    }

    /** The attempt's Paper was killed: records wait until it is back. */
    fun killed() {
        restarting = true
        joinedAgain.clear()
        sinceJoin.clear()
    }

    /** [player] is in the world of the Paper booted again: what it recorded until now shows the killed one. */
    fun joinedAgain(player: String) {
        latest.remove(player)
        joinedAgain += player
    }

    /** The attempt's Paper is back and the session heard so: every record since each player's join reaches it, in order. */
    fun restarted(): List<R> {
        restarting = false
        latest.clear()
        return sinceJoin.toList().also { sinceJoin.clear() }
    }
}
