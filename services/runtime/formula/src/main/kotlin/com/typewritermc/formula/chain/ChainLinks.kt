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
import com.typewritermc.types.ResourceId as AuthorResourceId

/** The resource and instance this compiled key names, as entries and their outputs are keyed at runtime. */
val CompiledResourceKey.identity: ResourceIdentity<*>
    get() = ResourceIdentity<Resource>(source.toResourceId(), InstancePath(context.instancePath.segments))

/** This drafted resource as a chain passes it. A draft has no instances. */
val ResourceId.chained: ResourceIdentity<*> get() = ResourceIdentity<Resource>(toResourceId())

/** This published link as a chain follows it, as the other [chainLink] does for a drafted one. */
fun CompiledEdge.chainLink(relations: Set<RelationId>): ChainLink? {
    if (relation !in relations) return null
    val link =
        when (val origin = origin) {
            is CompiledEdgeOrigin.RelationWrapper -> origin.value
            else -> unknownVariant(origin)
        }
    val outlet = link.firstLocation?.outlet
    return ChainLink(
        outlet?.let { source.source.pointOf(it) } ?: source.identity,
        outlet?.value ?: link.firstLocation?.ownField,
        link.inlet?.let { target.source.pointOf(it.toResourceId()) } ?: target.identity,
    )
}

/**
 * This drafted link as a chain follows it, or null when its relation is none of the chain [relations]. What a use connects
 * to an outlet of its book leaves from that outlet, and a link through an inlet arrives at that inlet, both of that use.
 */
fun LinkProjection.chainLink(relations: Set<RelationId>): ChainLink? =
    if (contract in relations) ChainLink(leaves, chainField, arrivesAt) else null

private val LinkProjection.leaves: ResourceIdentity<*> get() = firstLocation?.outlet?.let { first.pointOf(it) } ?: first.chained

private val LinkProjection.arrivesAt: ResourceIdentity<*>
    get() = inlet?.let { second.pointOf(it.toResourceId()) } ?: second.chained

/** What a chain knows the field of this link by. */
val LinkProjection.chainField: String? get() = firstLocation?.let { it.outlet?.value ?: it.ownField }

/** The inlet or outlet [point] of this use, as a draft knows it. A publication knows the copy of it by the same name. */
fun ResourceId.pointOf(point: AuthorResourceId): ResourceIdentity<*> = ResourceIdentity<Resource>(point, InstancePath(listOf(value)))

/** The resource's own field this path starts in. A link deeper in it, such as one in a list item, belongs to that field. */
val ValuePath.ownField: String? get() = (segments.firstOrNull() as? PathSegment.FieldWrapper)?.value?.name

/**
 * The outlet that a use of a book connects something to at this path. What a use gives its book is a record under one field,
 * with a field for each outlet, and in it what hangs there.
 */
val ValuePath.outlet: AuthorResourceId?
    get() {
        val (values, given) = segments.take(2).map { (it as? PathSegment.FieldWrapper)?.value?.name }.takeIf { it.size == 2 } ?: return null
        return given?.takeIf { values == USE_VALUES }?.let(::AuthorResourceId)
    }

/** The field of a use with what it gives its book. */
const val USE_VALUES: String = "values"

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
