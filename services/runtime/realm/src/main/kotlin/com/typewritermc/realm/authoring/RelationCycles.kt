package com.typewritermc.realm.authoring

import com.typewritermc.checking.InputIdentity
import com.typewritermc.formula.graph.GraphKey
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.type_catalog.RelationId
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The links of [contract] at one end of [resource]: [TraversalDirection.FORWARD] where it is the first end,
 * [TraversalDirection.REVERSE] where it is the second. Read as one fact, so a check's evidence names exactly these
 * links, and only the judgements at that end, so links at the other end, such as a page's elements when its owner is
 * asked, never rerun the reader.
 */
context(reads: RealmReads)
internal fun linksAtEnd(
    resource: ResourceId,
    contract: RelationId,
    direction: TraversalDirection,
): List<LinkProjection> =
    reads.read(Fact(InputIdentity.Incoming(resource, contract, direction))).flatMap { (it as EditExpectation.LinksWrapper).value.expected }

/**
 * [start] and every resource the judged links of [relations] reach from it in [direction], each once, so links saved in
 * a loop end too.
 */
context(reads: RealmReads)
internal fun reachedOver(
    start: Set<ResourceId>,
    relations: Set<RelationId>,
    direction: TraversalDirection,
): Set<ResourceId> {
    val reached = start.toMutableSet()
    val pending = ArrayDeque(start)
    while (pending.isNotEmpty()) {
        val resource = pending.removeFirst()
        relations
            .flatMap { linksAtEnd(resource, it, direction) }
            .map { if (direction == TraversalDirection.FORWARD) it.second else it.first }
            .forEach { if (reached.add(it)) pending.addLast(it) }
    }
    return reached
}

/**
 * Whether [resource] sits on a cycle of [contract]'s links. It reads the same query of each resource that links to it,
 * so the queries mirror the links: the graph finds every group of them that read each other, and each member takes
 * [onCycle]'s value, while a resource only downstream of a cycle computes false. Climbing toward predecessors keeps an
 * add cheap: a link added from a page changes the page's successors, so only the new element's query runs.
 *
 * A check's evidence holds the answer as one entry, not the links it climbed, which can reach far from [resource].
 */
internal data class OnCycle(
    val resource: ResourceId,
    val contract: RelationId,
) : RealmQuery<Boolean>,
    EvidenceEntry {
    context(reads: RealmReads)
    override fun compute(): Boolean {
        linksAtEnd(resource, contract, TraversalDirection.REVERSE).forEach { reads.read(OnCycle(it.first, contract)) }
        return false
    }

    override fun onCycle(members: Set<GraphKey<*>>): Boolean = true

    context(reads: RealmReads)
    override fun entry(): CheckEvidence = CheckEvidence.createCycle(resource = resource, relation = contract, expected = reads.read(this))
}
