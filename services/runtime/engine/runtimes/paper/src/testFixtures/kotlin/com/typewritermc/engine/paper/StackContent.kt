package com.typewritermc.engine.paper

import com.typewritermc.library.BookSetup
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.playtest.AttemptContent
import com.typewritermc.playtest.ContentLeftLive
import com.typewritermc.playtest.GamePlayer
import com.typewritermc.playtest.WrittenContent
import com.typewritermc.setup.Setup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.SetupRejected
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext
import java.util.UUID

/**
 * Content a game requirement owns in the stack's Realm: the pages of one book, declared with the setup DSL as
 * `content("e1-join-reward") { copy -> pages.sequencePage("join") { ... } }`. Each attempt writes a copy of its own
 * book and returns once the game Paper's engine applied it; once the body ended it deletes the copy and returns once
 * the engine applied that too.
 */
fun content(
    key: String,
    block: BookSetup.(AttemptCopy) -> Unit,
): AttemptContent = StackContent(key, block)

/** The setup of [copy]: its own book in the Realm's library, titled with its key as a book needs, holding what [block] declares. */
internal fun attemptSetup(
    copy: AttemptCopy,
    block: BookSetup.(AttemptCopy) -> Unit,
): Setup<*> =
    setup(copy.book) {
        library {
            books.book(copy.book) {
                title = copy.book
                block(copy)
            }
        }
    }

/**
 * One attempt's copy of a requirement's content: the [players] it is for, and the [book] key its books use, which no
 * other attempt's copy uses. Setup ids derive from keys, so a copy keyed with [book] never meets another attempt's.
 */
class AttemptCopy internal constructor(
    val players: List<GamePlayer>,
    val book: String,
)

private class StackContent(
    override val key: String,
    private val block: BookSetup.(AttemptCopy) -> Unit,
) : AttemptContent {
    override suspend fun write(players: List<GamePlayer>): WrittenContent {
        val copy = AttemptCopy(players, "$key-${UUID.randomUUID().toString().take(COPY_SUFFIX)}")
        val content = attemptSetup(copy, block)
        val author = StackAuthor.shared()
        try {
            author.write(content)
        } catch (rejected: SetupRejected) {
            // The Realm refused the edit, so it saved nothing.
            throw rejected
        } catch (
            @Suppress("TooGenericExceptionCaught") unpublished: Throwable,
        ) {
            // The copy saved, and its publication may have gone through after the wait gave up: it is removed and the
            // removal published, so no later publication carries it; one that cannot be removed is left live.
            val removed = withContext(NonCancellable) { runCatching { author.remove(content) } }
            removed.exceptionOrNull()?.let { throw ContentLeftLive(key, it).apply { addSuppressed(unpublished) } }
            throw unpublished
        }
        return WrittenCopy(author, content)
    }
}

/** A copy one attempt wrote, which it removes once. */
private class WrittenCopy(
    private val author: StackAuthor,
    private val content: Setup<*>,
) : WrittenContent {
    private var removed = false

    override suspend fun remove() {
        if (removed) return
        author.remove(content)
        removed = true
    }
}

/** How many characters of a random id set one attempt's copy apart. */
private const val COPY_SUFFIX = 8
