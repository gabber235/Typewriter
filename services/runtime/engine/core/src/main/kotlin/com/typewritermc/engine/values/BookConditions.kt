package com.typewritermc.engine.values

import com.typewritermc.authoring.append
import com.typewritermc.authoring.of
import com.typewritermc.elements.Entry
import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.Book
import com.typewritermc.library.BookFields
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.toValueAny
import skirout.editor.v1.type_catalog.ValueLocation
import java.util.logging.Level
import java.util.logging.Logger

/** The engine this graph runs on, which a book's condition reads as `engine`. */
internal data object ThisEngine : InputKey<EngineState, Engine> {
    override fun read(environment: EngineState): Engine = environment.engine
}

/**
 * Whether the condition of [book] holds for [protagonist] on this engine, read from the applied publication through the
 * same value read as entry values: a plain value as stored, a formula evaluated with `protagonist` and `engine`. It fails
 * closed: a book the publication does not hold, or a condition that fails to evaluate, applies to nobody, so a broken
 * book hides its content rather than showing it to everyone. A read with no answer yet ([NotLoaded]) is no answer: the
 * query fails as a recorded read and reruns once the input arrives.
 */
data class BookApplies(
    val book: ResourceIdentity<Book>,
    val protagonist: Protagonist,
) : Query<EngineState, Boolean>,
    MayBeSlow {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Boolean {
        if (reads.read(PublishedRecord(book.resource.toSkir())) == null) return false
        val engine = reads.read(ThisEngine)
        val at = ValueLocation.of(book.resource.toSkir()).append(BookFields.condition.path)
        return try {
            valueAt(at, reads, "the book ${book.resource.value}") { parameter, environment ->
                val value =
                    when (parameter.name) {
                        PROTAGONIST -> protagonist
                        ENGINE -> engine
                        else -> throw FormulaReadException("A book's condition reads ${parameter.name}, which a book does not have.")
                    }
                bindingOf(parameter.type).toValueAny(value, environment)
            } as Boolean? ?: true
        } catch (failure: FormulaReadException) {
            log.log(Level.WARNING, "The condition of the book ${book.resource.value} applies to nobody: ${failure.message}", failure)
            false
        }
    }

    private companion object {
        const val PROTAGONIST = "protagonist"
        const val ENGINE = "engine"
        val log: Logger = Logger.getLogger(BookApplies::class.java.name)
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
