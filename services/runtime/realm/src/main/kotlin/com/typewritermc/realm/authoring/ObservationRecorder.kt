package com.typewritermc.realm.authoring

import com.typewritermc.checking.InputIdentity
import com.typewritermc.types.catalog.DerivedOrigin

/** The one seam between a read and what it means: a reader reports each fact it read here. */
internal interface ObservationRecorder {
    fun observe(identity: InputIdentity)

    /**
     * Where a graph read over [reads] reads a node: from the graph of the reader's own view, as a query reads it, with
     * every fact the graph's answer read recorded on [reads] as its own, so its evidence is the query's.
     */
    fun graphLinks(reads: CapturedAuthoringReads): GraphLinks =
        GraphLinks { resource, selection ->
            val node = LinksAt(resource, selection)
            val (links, facts) =
                reads.view.read { graph ->
                    graph.read(node) to graph.readsOf(node) { it is Fact }.filterIsInstance<Fact>()
                }
            facts.forEach { reads.observeInput(it.identity) }
            links
        }

    /** What the binds of [reads]' catalog compute. */
    fun derivedTypes(reads: CapturedAuthoringReads): DerivedOrigin
}

/** Keeps every fact a reader read, in read order, for a reader outside a query: an edit's guard, a search, a plan. */
internal class DefaultObservationRecorder : ObservationRecorder {
    private val observed = linkedSetOf<InputIdentity>()

    /** Every fact read so far. */
    val inputs: Set<InputIdentity> get() = observed

    override fun observe(identity: InputIdentity) {
        observed += identity
    }

    /** What the view's binds compute: each runs once per view state, and what it read is evidence for this recorder too. */
    override fun derivedTypes(reads: CapturedAuthoringReads): DerivedOrigin =
        DerivedOrigin { owner, key ->
            reads.view.binds
                .answer(owner, key)
                .also { it.inputs.forEach(::observe) }
                .target
        }
}
