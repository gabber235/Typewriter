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
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldValue
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What chains carry through one publication, whose resources have [types], hold [fields] and are linked by [edges]. The engine that runs
 * it and the realm that applies its changes both read it, so they check a formula against the same outputs.
 */
class PublishedOutputs(
    private val types: Map<ResourceIdentity<*>, CheckedType>,
    private val fields: (ResourceIdentity<*>) -> Collection<FieldValue>,
    edges: Collection<CompiledEdge>,
    declarations: ChainDeclarations,
    catalog: CheckedCatalog,
) {
    val declared = DeclaredChains(declarations, catalog)
    val links = edges.mapNotNull { it.chainLink(declarations.relations) }
    private val linked by lazy { links.groupBy({ it.source }, { it.field }).mapValues { (_, fields) -> fields.toSet() } }
    private val onward by lazy { links.groupBy({ it.source }, { it.target }) }
    private val arrivals by lazy {
        declared.analyse(types.keys, links) { at ->
            types[at]?.let { type -> ChainStop(checkNotNull(type.use.named).definition, type, inputs(at), left(at)) }
        }
    }

    /** What the conditions and action inputs of [entry] can read, or null when no chain gets there and it asks for nothing. */
    fun at(entry: ResourceIdentity<*>): AvailableOutputs? = arrivals.at(entry)

    /** What every link into [entry] fills in. */
    fun inputs(entry: ResourceIdentity<*>): Set<DeclaredOutput> =
        types[entry]
            ?.use
            ?.named
            ?.let { declared.inputs(it.definition, fields(entry)) }
            .orEmpty()

    /** The names of the `let`s that the changes of [entry] keep for the entries after it. */
    fun keptNames(entry: ResourceIdentity<*>): Set<String> = left(entry).kept

    private fun left(entry: ResourceIdentity<*>): LeftByChanges =
        types[entry]?.use?.named?.let { declared.left(entry, it.definition, fields(entry)) } ?: LeftByChanges.NOTHING

    /** The fields [entry] has links in. */
    fun linkFields(entry: ResourceIdentity<*>): Set<String> = linked[entry].orEmpty().filterNotNullTo(hashSetOf())

    /** Everything a chain can come by once it left [entry]. */
    fun after(entry: ResourceIdentity<*>): Set<ResourceIdentity<*>> = setOf(entry).leadingAlong(onward) - entry

    /** What the formulas at [place] of [entry] can read. */
    fun readable(
        entry: ResourceId,
        place: FormulaPlace,
    ): List<FormulaOutput> {
        val identity = entry.chained
        val arriving = at(identity) ?: return emptyList()
        val type = types[identity] ?: return arriving.readable(identity, given = null)
        return declared.readable(arriving, identity, type, place, linked[identity].orEmpty(), left(identity))
    }

    /** The name of every output and input [entry] declares, wherever a chain takes it. */
    fun names(entry: ResourceId): Set<String> =
        types[entry.chained]
            ?.let { type -> type.use.named?.let { declared.names(it.definition, type) } }
            .orEmpty() + inputs(entry.chained).map { it.name } + keptNames(entry.chained)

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
            val fields = resources.associate { it.key.identity to it.value.payload.fields() }
            return PublishedOutputs(types.toMap(), { fields[it].orEmpty() }, edges, declarations, catalog)
        }
    }
}

private fun DataValue.fields(): Collection<FieldValue> = (this as? DataValue.RecordWrapper)?.value?.fields.orEmpty()

/**
 * What a formula of [entry] can read of these outputs, which chains bring to it, and of what the entry itself has [given]
 * by then, once its changes [dropped] what they do.
 */
fun AvailableOutputs.readable(
    entry: ResourceIdentity<*>,
    given: Set<DeclaredOutput>?,
    dropped: Map<OutputName, Boolean> = emptyMap(),
): List<FormulaOutput> {
    val available = (if (given == null) this else producing(entry, given)).losing(entry, dropped)
    return available.all.entries
        .filter { (produced, _) -> produced.producer.path == entry.path }
        .groupBy { (produced, _) -> OutputName(produced.producer.resource, produced.output.key) }
        .map { (name, found) ->
            val output = found.first().key.output
            // Sorted, so that evidence of the same outputs is the same whichever link was followed first.
            val types = found.map { it.key.output.type }.sortedBy { TypeUse.serializer.toJsonCode(it) }
            FormulaOutput(
                name,
                types.first(),
                found.all { it.value == Presence.Always },
                types.drop(1),
                called = output.name,
                isInput = output.input != null,
                isCovered = found.all { available.isCovered(it.key) },
                isKept = output.isKept,
                loss = available.lossOf(found.first().key),
            )
        }.sortedWith(compareBy({ it.called }, { it.name.producer.value }))
}
