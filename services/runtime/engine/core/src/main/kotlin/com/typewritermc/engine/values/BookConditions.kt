package com.typewritermc.engine.values

import com.typewritermc.authoring.append
import com.typewritermc.authoring.of
import com.typewritermc.elements.Entry
import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Engine
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.Book
import com.typewritermc.library.BookFields
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import skirout.editor.v1.type_catalog.ValueLocation
import java.util.logging.Logger

/** The engine this graph runs on, which a book's condition reads as `engine`. */
internal data object ThisEngine : InputKey<EngineState, Engine> {
    override fun read(environment: EngineState): Engine = environment.engine
}

/**
 * Whether [book] applies to [protagonist] on this engine: its condition holds, and for the copy that a use makes also that
 * of every book around it. It fails closed: a book the publication does
 * not hold, or a condition that fails to evaluate, applies to nobody, so a broken book hides its content rather than
 * showing it to everyone. It runs again only when the answer of the condition changes, so a condition that keeps failing
 * each second is logged once. A read with no answer yet ([NotLoaded]) is no answer: the query fails as a recorded read
 * and reruns once the input arrives.
 */
data class BookApplies(
    val book: ResourceIdentity<Book>,
    val protagonist: Protagonist,
) : Query<EngineState, Boolean> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Boolean = holds() && reads.read(BookAround(book))?.let { reads.read(BookApplies(it, protagonist)) } != false

    context(reads: QueryReads<EngineState>)
    private fun holds(): Boolean =
        when (val answer = reads.read(BookCondition(book, protagonist))) {
            is BookConditionAnswer.Holds -> {
                answer.holds
            }

            is BookConditionAnswer.Failed -> {
                log.warning("The condition of the book ${book.resource.value} applies to nobody: ${answer.message}")
                false
            }
        }

    private companion object {
        val log: Logger = Logger.getLogger(BookApplies::class.java.name)
    }
}

/** The book that the use which makes this copy of [book] stands in, or null when [book] is no copy. */
private data class BookAround(
    val book: ResourceIdentity<Book>,
) : Query<EngineState, ResourceIdentity<Book>?> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): ResourceIdentity<Book>? =
        reads.read(PublishedCopies)?.bookAround(book.path.segments)?.let { (outer, path) ->
            ResourceIdentity(outer.toResourceId(), InstancePath(path))
        }
}

private sealed interface BookConditionAnswer {
    data class Holds(
        val holds: Boolean,
    ) : BookConditionAnswer

    data class Failed(
        val message: String?,
    ) : BookConditionAnswer
}

/**
 * What the condition of [book] gives for [protagonist], read from the applied publication through the same value read as
 * entry values: a plain value as stored, a formula evaluated with `protagonist` and `engine`, and again each second when
 * it reads the clock.
 */
private data class BookCondition(
    val book: ResourceIdentity<Book>,
    val protagonist: Protagonist,
) : Query<EngineState, BookConditionAnswer>,
    MayBeSlow {
    context(reads: QueryReads<EngineState>)
    override fun compute(): BookConditionAnswer {
        if (reads.read(PublishedRecord(book.resource.toSkir())) == null) return BookConditionAnswer.Holds(false)
        val at = ValueLocation.of(book.resource.toSkir()).append(BookFields.condition.path)
        return try {
            val owner = "the book ${book.resource.value}"
            BookConditionAnswer.Holds(valueAt(at, reads, owner, book.path, contextOf = askedOf(protagonist, owner)) as Boolean? ?: true)
        } catch (failure: FormulaReadException) {
            BookConditionAnswer.Failed(failure.message)
        }
    }
}

/**
 * The condition of every book of the applied publication for every protagonist this engine holds. Observed, it keeps
 * each condition demanded from the moment a session is held, so an occurrence reads a kept answer, and a change of what
 * a condition reads reaches candidates and links before the next occurrence asks.
 */
data object HeldBookConditions : Query<EngineState, Map<Pair<ResourceIdentity<Book>, Protagonist>, RuleAnswer<Boolean>>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Map<Pair<ResourceIdentity<Book>, Protagonist>, RuleAnswer<Boolean>> {
        val protagonists = reads.read(HeldSubjects).filterIsInstance<Protagonist>()
        val books = reads.read(AppliedContent).entries(Entry::class).mapNotNullTo(linkedSetOf()) { it.book }
        return books
            .flatMap { book -> protagonists.map { book to it } }
            .associateWith { (book, protagonist) ->
                answerOf { reads.read(BookApplies(book, protagonist)) }
            }
    }
}
