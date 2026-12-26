package com.typewritermc.formula.chain

import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Resource
import com.typewritermc.types.relation
import com.typewritermc.types.toResourceId
import com.typewritermc.types.unknownVariant
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledEdgeOrigin
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** The resource and instance this compiled key names, as entries and their outputs are keyed at runtime. */
val CompiledResourceKey.identity: ResourceIdentity<*>
    get() = ResourceIdentity<Resource>(source.toResourceId(), InstancePath(context.instancePath.segments))

/** This drafted resource as a chain passes it. A draft has no instances. */
val ResourceId.chained: ResourceIdentity<*> get() = ResourceIdentity<Resource>(toResourceId())

/** This published link as a chain follows it, or null when its relation is none of the chain [relations]. */
fun CompiledEdge.chainLink(relations: Set<RelationId>): ChainLink? {
    if (relation !in relations) return null
    val location =
        when (val origin = origin) {
            is CompiledEdgeOrigin.RelationWrapper -> origin.value.firstLocation
            else -> unknownVariant(origin)
        }
    return ChainLink(source.identity, location?.ownField, target.identity)
}

/** This drafted link as a chain follows it, or null when its relation is none of the chain [relations]. */
fun LinkProjection.chainLink(relations: Set<RelationId>): ChainLink? =
    if (contract in relations) ChainLink(first.chained, firstLocation?.ownField, second.chained) else null

/** The resource's own field this path starts in. A link deeper in it, such as one in a list item, belongs to that field. */
private val ValuePath.ownField: String? get() = (segments.firstOrNull() as? PathSegment.FieldWrapper)?.value?.name

/** These links split into sequences that no link connects, each under every resource it passes. */
fun sequencesOf(links: Collection<ChainLink>): Map<ResourceIdentity<*>, Set<ChainLink>> {
    val touching = HashMap<ResourceIdentity<*>, MutableList<ChainLink>>()
    links.forEach { link -> setOf(link.source, link.target).forEach { touching.getOrPut(it, ::mutableListOf) += link } }
    val sequences = HashMap<ResourceIdentity<*>, Set<ChainLink>>()
    touching.keys.forEach { start ->
        if (start in sequences) return@forEach
        val sequence = linkedSetOf<ChainLink>()
        val members = linkedSetOf(start)
        val pending = ArrayDeque(members)
        while (pending.isNotEmpty()) {
            touching.getValue(pending.removeFirst()).forEach { link ->
                sequence += link
                listOf(link.source, link.target).filterTo(pending) { members.add(it) }
            }
        }
        members.forEach { sequences[it] = sequence }
    }
    return sequences
}
