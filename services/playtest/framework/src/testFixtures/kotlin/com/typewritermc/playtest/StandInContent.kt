package com.typewritermc.playtest

/**
 * Content standing in for what a system under test would write: it records each write, change and removal in
 * [events], so a test sees when the attempt ran them, and its liveness names the publication [selected] gives at each
 * ask. With [removalFails], removing it fails.
 */
class StandInContent(
    private val events: MutableList<String>,
    private val removalFails: Boolean = false,
    private val selected: () -> String? = { "mine" },
) : AttemptContent {
    override val key = "stand-in"

    override val liveness = ContentLiveness { selected() }

    override suspend fun write(players: List<GamePlayer>): WrittenContent {
        events += "write for ${players.joinToString { it.name }}"
        return object : WrittenContent {
            override suspend fun change() {
                events += "change"
            }

            override suspend fun remove() {
                events += "remove"
                if (removalFails) throw IllegalStateException("the stand in content could not be removed")
            }
        }
    }
}
