package com.typewritermc.realm.authoring

import com.typewritermc.authoring.edit.KeptReads
import com.typewritermc.authoring.edit.ReadObserver

/** The one seam between a read and what it means: a reader reports each fact it read here. */
internal interface ObservationRecorder : ReadObserver {
    /**
     * What [query] answers for a reader over [reads]: from the graph of the reader's own view, as a query reads it, with
     * every fact the graph's answer read recorded on [reads] as its own, so its evidence is the query's. The graph keeps
     * the answer, so every reader of one view state shares one computation of it.
     */
    fun <T> answer(
        reads: CapturedAuthoringReads,
        query: RealmQuery<T>,
    ): T {
        // The block may run twice (ViewAnswers.reading), so the facts are recorded once, after it.
        val (answer, facts) =
            reads.view.read { graph ->
                graph.read(query) to graph.readsOf(query) { it is Fact }.filterIsInstance<Fact>()
            }
        facts.forEach { reads.observeInput(it.identity) }
        return answer
    }
}

/**
 * Keeps every fact a reader read, in read order, for a reader outside a query: an edit's guard, a search, a plan. The
 * facts behind an answer are recorded the first time the reader asks for it in one view, so asking again costs nothing.
 */
internal class DefaultObservationRecorder :
    KeptReads(),
    ObservationRecorder {
    private var answeredIn: AuthoringView? = null
    private val answers = HashMap<RealmQuery<*>, Any?>()

    override fun <T> answer(
        reads: CapturedAuthoringReads,
        query: RealmQuery<T>,
    ): T {
        val view = reads.view
        if (answeredIn !== view) {
            answers.clear()
            answeredIn = view
        }
        if (query !in answers) answers[query] = super<ObservationRecorder>.answer(reads, query)
        @Suppress("UNCHECKED_CAST")
        return answers[query] as T
    }
}
