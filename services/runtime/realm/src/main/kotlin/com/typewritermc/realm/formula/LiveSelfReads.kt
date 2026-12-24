package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.formula.check.namedResources
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.live.DecidesLiveDefinition
import com.typewritermc.live.LIVE_NEEDS_RELATION_FAMILY_ID
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.linksAtEnd
import com.typewritermc.realm.authoring.relations
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.toSkir
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.RelationFamilyId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The formulas of [resource] that decide live values about it and need one of those values themselves, each reported
 * where it is written. A resource caught only through another one's formula has nothing to change, so it has no finding.
 */
internal data class LiveSelfReads(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val itself = ValueLocation.of(resource)
        if (!decidesLive(resource) || !reads.read(NeedsItself(itself))) return emptyList()
        return reads.read(FormulasOf(resource)).mapNotNull { site ->
            val through = needsOf(site).filter { reads.read(NeedsItself(it)) }
            if (through.isEmpty()) return@mapNotNull null
            ContentFinding(
                code = "live_reads_itself",
                message = "This formula needs a live value that it decides itself.",
                at = site.at,
                related = through - itself,
            )
        }
    }
}

/**
 * Whether what is at [at] needs itself: the value of a field, or, for a whole resource, the live values about it. It
 * reads the same query of everything [at] needs, so the graph finds each group that needs each other, as [OnCycle] does
 * for links. What only leads to such a group computes false.
 */
private data class NeedsItself(
    val at: ValueLocation,
) : RealmQuery<Boolean> {
    context(reads: RealmReads)
    override fun compute(): Boolean {
        val whole = at.path.segments.isEmpty()
        if (!whole || decidesLive(at.resource)) {
            reads
                .read(FormulasOf(at.resource))
                .filter {
                    it.holder.path.segments
                        .take(at.path.segments.size) == at.path.segments
                }.forEach { site -> needsOf(site).forEach { reads.read(NeedsItself(it)) } }
        }
        if (whole) {
            relations
                .filter { RelationFamilyId(value = LIVE_NEEDS_RELATION_FAMILY_ID) in it.families }
                .flatMap { linksAtEnd(at.resource, it.id, TraversalDirection.REVERSE) }
                .forEach { reads.read(NeedsItself(ValueLocation.of(it.first))) }
        }
        return false
    }

    override fun onCycle(members: Set<GraphKey<*>>): Boolean = true
}

/** What the formula at [site] needs: the value a resource it names gives, the field it reads of it, or else what is live about it. */
context(reads: RealmReads)
private fun needsOf(site: FormulaSite): List<ValueLocation> {
    val values = valuesOf(reads)
    return reads
        .read(CheckFormula(site.at))
        ?.tree
        ?.namedResources()
        .orEmpty()
        .map { named ->
            val id = named.id.toSkir()
            values.export(id) ?: ValueLocation.of(id).let { whole -> named.field?.let(whole::field) ?: whole }
        }.distinct()
}

context(reads: RealmReads)
private fun decidesLive(resource: ResourceId): Boolean {
    val authored = tracked()
    val type = authored.configuredType(resource) ?: return false
    return authored.typeCatalog.isNominalSubtype(type, DecidesLiveDefinition.id)
}
