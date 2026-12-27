package com.typewritermc.formula.chain

import com.typewritermc.discovery.ChainDeclarations
import com.typewritermc.formula.check.FormulaOutput
import com.typewritermc.formula.check.OutputName
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.named
import com.typewritermc.types.use
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledResource
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What chains carry through one publication, whose resources have [types] and are linked by [edges]. The engine that runs
 * it and the realm that applies its changes both read it, so they check a formula against the same outputs.
 */
class PublishedOutputs(
    private val types: Map<ResourceIdentity<*>, CheckedType>,
    edges: Collection<CompiledEdge>,
    declarations: ChainDeclarations,
    catalog: CheckedCatalog,
) {
    val declared = DeclaredChains(declarations, catalog)
    val links = edges.mapNotNull { it.chainLink(declarations.relations) }
    private val linked by lazy { links.groupBy({ it.source }, { it.field }).mapValues { (_, fields) -> fields.toSet() } }
    private val arrivals by lazy {
        declared.analyse(types.keys, links) { at ->
            types[at]?.let { type -> ChainStop(checkNotNull(type.use.named).definition, type) }
        }
    }

    /** What the conditions and action inputs of [entry] can read, or null when no chain gets there. */
    fun at(entry: ResourceIdentity<*>): AvailableOutputs? = arrivals.at(entry)

    /** What the formulas of [entry] can read, those of its own [changes] or any other. */
    fun readable(
        entry: ResourceId,
        changes: Boolean,
    ): List<FormulaOutput> {
        val identity = entry.chained
        val given = if (changes) types[identity]?.let { declared.given(it, linked[identity].orEmpty()) } else null
        return at(identity)?.readable(identity, given).orEmpty()
    }

    /** The name of every output [entry] declares, wherever a chain takes it. */
    fun names(entry: ResourceId): Set<String> =
        types[entry.chained]
            ?.use
            ?.named
            ?.let { declared.names(it.definition) }
            .orEmpty()

    companion object {
        /** The outputs of a publication that is read from its compiled [resources]. */
        fun of(
            resources: Collection<CompiledResource>,
            edges: Collection<CompiledEdge>,
            declarations: ChainDeclarations,
            catalog: CheckedCatalog,
        ): PublishedOutputs {
            val types =
                resources.mapNotNull { resource ->
                    (catalog.resolve(resource.actualType.use) as? Resolution.Ready)?.let { resource.key.identity to it.value }
                }
            return PublishedOutputs(types.toMap(), edges, declarations, catalog)
        }
    }
}

/**
 * What a formula of [entry] can read of these outputs, which chains bring to it. For its changes it can also read what the
 * entry itself has [given], since they are made once its action is done.
 */
fun AvailableOutputs.readable(
    entry: ResourceIdentity<*>,
    given: LinkOutputs?,
): List<FormulaOutput> {
    val available = if (given == null) this else producing(entry, given)
    return available.all.entries
        .filter { (produced, _) -> produced.producer.path == entry.path }
        .groupBy { (produced, _) -> OutputName(produced.producer.resource, produced.output.name) }
        .map { (name, found) ->
            // Sorted, so that evidence of the same outputs is the same whichever link was followed first.
            val types = found.map { it.key.output.type }.sortedBy { TypeUse.serializer.toJsonCode(it) }
            FormulaOutput(name, types.first(), found.all { it.value == Presence.Always }, types.drop(1))
        }.sortedWith(compareBy({ it.name.output }, { it.name.producer.value }))
}
