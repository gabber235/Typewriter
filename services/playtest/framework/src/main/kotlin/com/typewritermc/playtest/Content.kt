package com.typewritermc.playtest

/**
 * Content an attempt owns: written for its claimed players before its body runs, and removed again before they go back
 * to the pool. Attempts side by side share one Paper and reuse players, so content that outlives its attempt would
 * reach the next one. [key] names what is written; each attempt writes a copy of its own.
 */
interface AttemptContent {
    /** What this content is, the same for every attempt that writes it. */
    val key: String

    /** Says which publication runs what the content last wrote. */
    val liveness: ContentLiveness

    /** Writes the content for [players] and returns it as written, once the system under test published it. */
    suspend fun write(players: List<GamePlayer>): WrittenContent
}

/** Content one attempt wrote. */
interface WrittenContent {
    /**
     * Writes the changed form the content's declaration names, in place of what it wrote. A body calls it; the
     * attempt waits until the change runs on its Paper before the body goes on, and removes the changed content
     * afterwards.
     */
    suspend fun change(): Unit = throw UnsupportedOperationException("this content declares no changed form")

    /**
     * Removes the content. A body may call it to see what follows a removal; the attempt waits until the removal runs
     * on its Paper before the body goes on, and removing it again afterwards changes nothing.
     */
    suspend fun remove()
}

/**
 * Says which publication runs content as it was last written: the publication the system under test selects now,
 * which carries every change saved before it. Content runs on an attempt's Paper once the Typewriter engine there
 * applies it.
 */
fun interface ContentLiveness {
    /** The publication selected now, or null before the first. */
    suspend fun selected(): String?
}
