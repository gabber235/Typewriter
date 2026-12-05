package com.typewritermc.playtest.typewriter

import java.util.UUID

/** Work counted for [players], or for no player in particular when null, under [name]; [parked] work holds no tick. */
internal data class Counted(
    val players: Set<UUID>?,
    val name: String,
    val parked: Boolean,
)

/** Counts work in memory: what is open now, and each failure as its name and cause. */
internal class RecordedCounter : WorkCounter {
    val open = mutableListOf<Counted>()
    val failures = mutableListOf<Pair<String, String?>>()

    override fun begin(
        players: Set<UUID>?,
        name: String,
        parked: Boolean,
    ): WorkCounter.Counted {
        val counted = Counted(players, name, parked)
        open += counted
        return object : WorkCounter.Counted {
            override fun end() {
                open -= counted
            }

            override fun failed(cause: Throwable) {
                open -= counted
                failures += name to cause.message
            }
        }
    }
}
