package com.typewritermc.playtest

/**
 * Content an attempt owns in the system under test: written for its claimed players before its body runs, and removed
 * again once the body ended, however it ended. Content reaches every player of the game, so content that outlives its
 * attempt would reach every later one: a session whose attempt could not remove its content queues no further attempt
 * ([ContentLeftLive]). [key] names what is written; each attempt writes a copy of its own.
 */
interface AttemptContent {
    /** What this content is, the same for every attempt that writes it. */
    val key: String

    /** Writes the content for [players] and returns it as written, once the system under test runs it. */
    suspend fun write(players: List<GamePlayer>): WrittenContent
}

/** Content one attempt wrote. */
interface WrittenContent {
    /** Removes the content; returns once the system under test runs without it. */
    suspend fun remove()
}

/**
 * Content an attempt wrote and could not remove, for [cause]: it is still live in the system under test, so every later
 * attempt would run on top of it.
 */
class ContentLeftLive(
    val key: String,
    cause: Throwable,
) : IllegalStateException("content $key is still live, as its removal failed: ${cause.message}", cause)
