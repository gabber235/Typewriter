package com.typewritermc.playtest

/**
 * Content an attempt owns: written for its claimed players before its body runs, and removed again before they go back
 * to the pool. Content runs on every Paper of the system under test, a Paper of its own too, so content that outlives
 * its attempt would reach every later one: a session whose attempt could not remove its content queues no further
 * attempt ([ContentLeftLive]). [key] names what is written; each attempt writes a copy of its own.
 */
interface AttemptContent {
    /** What this content is, the same for every attempt that writes it. */
    val key: String

    /** Says which publication runs what the content last wrote. */
    val liveness: ContentLiveness

    /** Writes the content for [players] and returns it as written, once the system under test published it. */
    suspend fun write(players: List<GamePlayer>): WrittenContent
}

/**
 * Content an attempt wrote and could not remove, for [cause]: it is still live in the system under test, so every later
 * attempt would run on top of it.
 */
class ContentLeftLive(
    val key: String,
    cause: Throwable,
) : IllegalStateException("content $key is still live, as its removal failed: ${cause.message}", cause)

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
 * Content an attempt wrote, as its body sees it: each change or removal returns once it runs on the attempt's Paper, with
 * the tick it went live after, which starts the windows after it as any stimulus does.
 */
interface LiveContent {
    /** Writes the content's changed form; the mark is the tick after which the change runs. */
    suspend fun change(): Mark

    /** Removes the content; the mark is the tick after which the removal runs, the first removal's when removed again. */
    suspend fun remove(): Mark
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
