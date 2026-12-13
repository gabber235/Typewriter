package com.typewritermc.playtest

/**
 * Content standing in for what a system under test would write, keyed [key]: it records each write and removal in
 * [events], so a test sees when the attempt ran them. With [writeFails] its write fails, having written nothing; with
 * [removalFails] its removal fails.
 */
class StandInContent(
    private val events: MutableList<String>,
    override val key: String = "stand-in",
    private val writeFails: Boolean = false,
    private val removalFails: Boolean = false,
) : AttemptContent {
    override suspend fun write(players: List<GamePlayer>): WrittenContent {
        events += "write $key for ${players.joinToString { it.name }}"
        if (writeFails) throw IllegalStateException("the stand in content $key could not be written")
        return object : WrittenContent {
            override suspend fun remove() {
                events += "remove $key"
                if (removalFails) throw IllegalStateException("the stand in content $key could not be removed")
            }
        }
    }
}
