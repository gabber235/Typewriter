package com.typewritermc.engine.paper

import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.formula.Var
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.BookImport
import com.typewritermc.library.BookSetup
import com.typewritermc.library.Imports
import com.typewritermc.library.book
import com.typewritermc.library.condition
import com.typewritermc.library.imports
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.playtest.AttemptContent
import com.typewritermc.playtest.ContentLeftLive
import com.typewritermc.playtest.GamePlayer
import com.typewritermc.playtest.WrittenContent
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.setup.Setup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.SetupRejected
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.Ref
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/**
 * Content a game requirement owns in the stack's Realm: the pages of one book, declared with the setup DSL as
 * `mutableContent("e1-join-reward") { copy -> pages.sequencePage("join") { ... } }`. Each attempt writes a copy of its own
 * book and returns once the game Paper's engine applied it; once the body ended it deletes the copy and returns once
 * the engine applied that too. The block may read [AttemptCopy.changed] to declare a changed form, which the body writes
 * with `content.single().change()`.
 */
fun mutableContent(
    key: String,
    block: BookSetup.(AttemptCopy) -> Unit,
): AttemptContent = MutableStackContent(key, block)

/** Immutable content is published once per run and selected by a stored variable for each attempt's players. */
fun content(
    key: String,
    block: BookSetup.() -> Unit,
): AttemptContent = SharedStackContent(key, block)

/** [content] about the things of the game of [types], which the stack's Realm keeps under ids of its own. */
fun contentAbout(
    key: String,
    vararg types: TypeDefinitionId,
    block: BookSetup.(List<GameThing>) -> Unit,
): AttemptContent = GameContent(key, types.toList(), block)

private class GameContent(
    override val key: String,
    private val types: List<TypeDefinitionId>,
    private val block: BookSetup.(List<GameThing>) -> Unit,
) : AttemptContent {
    override suspend fun write(players: List<GamePlayer>): WrittenContent {
        val things = types.map { StackAuthor.shared().gameThing(it) }
        return SharedStackContent(key) { block(things) }.write(players)
    }
}

internal fun sharedSetup(
    key: String,
    block: BookSetup.() -> Unit,
): Setup<SetupHandle<Variable<Protagonist, Boolean>>> =
    setup(key) {
        library {
            val gate =
                books.book("$key-audience") {
                    title("$key audience")
                    pages.staticPage("selection") {
                        elements.variable<Protagonist, Boolean>(
                            "playtest-content",
                            ProtagonistDefinition.id.use(),
                            ScalarKind.BOOLEAN.use,
                        ) {
                            keys(perPlayer)
                            name("playtest_content")
                            holds(oneValue(ScalarKind.BOOLEAN.use, Var.Value(false)))
                        }
                    }
                }
            val audience = books.idOf("$key-audience")
            books.book(key) {
                title(key)
                imports(Imports(books = listOf(BookImport(Ref(audience)))))
                condition(Var.Computed(boundFormula("playtest_content", mapOf("playtest_content" to gate.id.toSkir()))))
                block()
            }
            gate
        }
    }

private data class SharedBook(
    val author: StackAuthor,
    val gate: ResourceIdentity<Variable<Protagonist, Boolean>>,
)

private object SharedBooks {
    private val run = UUID.randomUUID().toString().take(COPY_SUFFIX)
    private val published = ConcurrentHashMap<String, CompletableDeferred<SharedBook>>()

    suspend fun get(
        key: String,
        block: BookSetup.() -> Unit,
    ): SharedBook {
        val pending = CompletableDeferred<SharedBook>()
        val previous = published.putIfAbsent(key, pending)
        if (previous != null) return previous.await()
        try {
            val setup = sharedSetup("$key-$run", block)
            val author = StackAuthor.shared()
            author.writeOwned(setup, key)
            return SharedBook(author, ResourceIdentity(setup.handles.id)).also { pending.complete(it) }
        } catch (
            @Suppress("TooGenericExceptionCaught") failure: Throwable,
        ) {
            published.remove(key, pending)
            pending.completeExceptionally(failure)
            throw failure
        }
    }
}

private class SharedStackContent(
    override val key: String,
    private val block: BookSetup.() -> Unit,
) : AttemptContent {
    override suspend fun write(players: List<GamePlayer>): WrittenContent {
        require(players.isNotEmpty()) { "Content needs the attempt's players" }
        val shared = SharedBooks.get(key, block)
        val attempted = mutableListOf<GamePlayer>()
        try {
            for (player in players) {
                attempted += player
                shared.author.select(player, shared.gate, true)
            }
        } catch (
            @Suppress("TooGenericExceptionCaught") failure: Throwable,
        ) {
            val cleanup =
                withContext(NonCancellable) {
                    runCatching { attempted.forEach { shared.author.select(it, shared.gate, false, awaitApplied = false) } }
                }
            cleanup.exceptionOrNull()?.let { throw ContentLeftLive(key, it).apply { addSuppressed(failure) } }
            throw failure
        }
        return object : WrittenContent {
            override suspend fun change(): Unit = error("Shared content is immutable; use mutableContent")

            override suspend fun remove() {
                players.forEach { shared.author.select(it, shared.gate, false, awaitApplied = false) }
            }
        }
    }
}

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
                    title("${copy.book} audience")
                    pages.staticPage("audience") {
                        copy.players.mapIndexed { index, player ->
                            val name = "player${index + 1}"
                            name to
                                elements.definition<Protagonist>(name, ProtagonistDefinition.id.use()) {
                                    this.name(name)
                                    value(Var.Value(Protagonist(PrincipalId(PrincipalId.MINECRAFT, player.uuid.toString()))))
                                }
                        }
                    }
                }
            val audienceBook = books.idOf("${copy.book}-audience")
            books.book(copy.book) {
                title(copy.book)
                imports(Imports(books = listOf(BookImport(Ref(audienceBook)))))
                condition(
                    Var.Computed(
                        boundFormula(
                            audience.joinToString(" || ") { (name) -> "protagonist == $name" },
                            audience.associate { (name, definition) -> name to definition.id.toSkir() },
                        ),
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

private class MutableStackContent(
    override val key: String,
    private val block: BookSetup.(AttemptCopy) -> Unit,
) : AttemptContent {
    override suspend fun write(players: List<GamePlayer>): WrittenContent {
        val copy = AttemptCopy(players, "$key-${UUID.randomUUID().toString().take(COPY_SUFFIX)}")
        val content = attemptSetup(copy, block)
        val author = StackAuthor.shared()
        author.writeOwned(content, key)
        return WrittenCopy(author, content) { attemptSetup(AttemptCopy(copy.players, copy.book, changed = true), block) }
    }
}

private suspend fun StackAuthor.writeOwned(
    content: Setup<*>,
    key: String,
) {
    try {
        write(content)
    } catch (rejected: SetupRejected) {
        throw rejected
    } catch (
        @Suppress("TooGenericExceptionCaught") unpublished: Throwable,
    ) {
        // A saved edit can have published despite a lost reply. Remove it before releasing ownership.
        val removed = withContext(NonCancellable) { runCatching { remove(content) } }
        removed.exceptionOrNull()?.let { throw ContentLeftLive(key, it).apply { addSuppressed(unpublished) } }
        throw unpublished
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
