package com.typewritermc.region.data

import com.typewritermc.engine.paper.entry.entries.AudienceEntry
import com.typewritermc.region.entries.audience.BoundaryProximityAudienceEntry
import com.typewritermc.region.entries.audience.InRegionAudienceEntry

/**
 * The ids that lie on a cycle of [carriersOf], which maps each carried definition to the carried
 * definition its carrier audience reads, or `null` when it reads none. A definition that only
 * leads into a cycle is not part of it.
 */
internal fun carrierCycles(carriersOf: Map<String, String?>): Set<String> {
    val onCycle = mutableSetOf<String>()
    val settled = mutableSetOf<String>()
    for (start in carriersOf.keys) {
        val path = mutableListOf<String>()
        var current: String? = start
        while (current != null && current in carriersOf && current !in settled && current !in path) {
            path.add(current)
            current = carriersOf[current]
        }
        if (current != null && current in path) onCycle.addAll(path.subList(path.indexOf(current), path.size))
        settled.addAll(path)
    }
    return onCycle
}

/** The definition [audience] reads membership of, or `null` when it reads no named region. */
internal fun regionReadBy(audience: AudienceEntry): RegionDefinitionEntry? {
    val data = when (audience) {
        is InRegionAudienceEntry -> audience.region
        is BoundaryProximityAudienceEntry -> audience.region
        else -> return null
    }
    return (data as? RegionReferenceData)?.definition?.get()
}
