package com.typewritermc.engine.paper

import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.formula.Var
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.library.BookSetup
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.playtest.AttemptContent
import com.typewritermc.playtest.ContentLeftLive
import com.typewritermc.playtest.GamePlayer
import com.typewritermc.playtest.WrittenContent
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.setup.Setup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.SetupRejected
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext
import java.util.UUID

/**
 * Content a game requirement owns in the stack's Realm: the pages of one book, declared with the setup DSL as
 * `content("e1-join-reward") { copy -> pages.sequencePage("join") { ... } }`. Each attempt writes a copy of its own
 * book and returns once the game Paper's engine applied it; once the body ended it deletes the copy and returns once
 * the engine applied that too. The block may read [AttemptCopy.changed] to declare a changed form, which the body writes
 * with `content.single().change()`.
 */
fun content(
    key: String,
    block: BookSetup.(AttemptCopy) -> Unit,
): AttemptContent = StackContent(key, block)

/**
 * The setup of [copy]: its own book in the Realm's library, titled with its key as a book needs, holding what [block]
 * declares, and applying only to the attempt's players, so the content of one attempt never reaches a player of another.
 * A Definition per player, on a static page of an audience book, holds the player's Protagonist, and the book's condition
 * names each. The audience is a book of its own because a setup creates each part with its references, so a reference
 * names a part created before it.
 */
internal fun attemptSetup(
    copy: AttemptCopy,
    block: BookSetup.(AttemptCopy) -> Unit,
): Setup<*> =
    setup(copy.book) {
        library {
            val audience =
                books.book("${copy.book}-audience") {
                    title = "${copy.book} audience"
                    pages.staticPage("audience") {
                        copy.players.mapIndexed { index, player ->
                            val name = "player${index + 1}"
                            name to
                                elements.definition<Protagonist>(name, ProtagonistDefinition.id.use()) {
                                    this.name = name
                                    value = Var.Value(Protagonist(PrincipalId(PrincipalId.MINECRAFT, player.uuid.toString())))
                                }
                        }
                    }
                }
            books.book(copy.book) {
                title = copy.book
                condition =
                    Var.Computed(
                        boundFormula(
                            audience.joinToString(" || ") { (name) -> "protagonist == $name" },
                            audience.associate { (name, definition) -> name to definition.id.toSkir() },
                        ),
                    )
                block(copy)
            }
        }
    }

/**
 * One attempt's copy of a requirement's content: the [players] it is for, the [book] key its books use, which no other
 * attempt's copy uses, and whether it is the [changed] form the body asked for. Setup ids derive from keys, so a copy
 * keyed with [book] never meets another attempt's, and its changed form changes the fields of the same parts.
 */
class AttemptCopy internal constructor(
    val players: List<GamePlayer>,
    val book: String,
    val changed: Boolean = false,
) {
    init {
        require(players.isNotEmpty()) { "The copy $book applies to the players of its attempt, so it needs one." }
    }
}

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
        return WrittenCopy(author, content) { attemptSetup(AttemptCopy(copy.players, copy.book, changed = true), block) }
    }
}

/** A copy one attempt wrote: its [content] as last written, and the setup of its [changed] form. */
private class WrittenCopy(
    private val author: StackAuthor,
    private var content: Setup<*>,
    private val changed: () -> Setup<*>,
) : WrittenContent {
    override suspend fun change() {
        val next = changed()
        author.change(content, next)
        content = next
    }

    override suspend fun remove() = author.remove(content)
}

/** How many characters of a random id set one attempt's copy apart. */
private const val COPY_SUFFIX = 8
