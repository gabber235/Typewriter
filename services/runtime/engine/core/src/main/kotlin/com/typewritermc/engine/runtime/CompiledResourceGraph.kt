package com.typewritermc.engine.runtime

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.complete
import com.typewritermc.elements.Cue
import com.typewritermc.elements.Element
import com.typewritermc.engine.Root
import com.typewritermc.engine.dataValue
import com.typewritermc.engine.relation
import com.typewritermc.library.Page
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.ownsResources
import com.typewritermc.types.use
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.compiled_content.CompilationContext
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.compiled_content.CompiledResource
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.compiled_content.RuntimeCompilationFacts
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.ChosenArgument
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.reflect.KClass

/**
 * Hydrated resource roles and the compiled links between them. [records] holds each resource as it was stored, by its
 * resource at its root compilation, with the content types it declares, so the engine graph reads its values as the
 * realm's do; [exports] holds, by the same resource, the path inside it a formula naming it reads, as the realm compiled
 * its exports; [typeArguments] holds each resource's type arguments as the Kotlin classes they bind to.
 */
class CompiledResourceGraph private constructor(
    val resources: Map<CompiledResourceKey, Any>,
    val edges: List<CompiledEdge>,
    private val ownershipRelations: Set<RelationId>,
    val records: Map<ResourceId, AuthoringRecord>,
    val exports: Map<ResourceId, ValuePath>,
    val typeArguments: Map<CompiledResourceKey, List<KClass<*>>>,
) {
    val elements: Map<CompiledResourceKey, Element> =
        resources
            .mapNotNull { (key, value) ->
                (value as? Element)?.let { key to it }
            }.toMap()

    val cues: Map<CompiledResourceKey, Cue> =
        resources
            .mapNotNull { (key, value) ->
                (value as? Cue)?.let { key to it }
            }.toMap()

    fun immediateOwner(key: CompiledResourceKey): CompiledResourceKey? =
        edges
            .singleOrNull { edge ->
                edge.target == key &&
                    edge.relation in ownershipRelations
            }?.source

    fun pageOf(key: CompiledResourceKey): CompiledResourceKey? {
        val visited = hashSetOf<CompiledResourceKey>()
        var current: CompiledResourceKey? = key
        while (current != null && visited.add(current)) {
            if (resources[current] is Page) return current
            current = immediateOwner(current)
        }
        return null
    }

    companion object {
        fun assemble(
            facts: List<RuntimeCompilationFacts>,
            relations: Collection<RelationContract>,
            catalog: CheckedCatalog,
            bindings: NativeBindingRegistry,
        ): CompiledResourceGraph {
            val records = linkedMapOf<CompiledResourceKey, CompiledResource>()
            val edges = linkedSetOf<CompiledEdge>()
            facts.forEach { compilation ->
                require(compilation.resources.any { it.key == compilation.root }) {
                    "Compiled Page root is absent from its shard."
                }
                compilation.resources.forEach { record ->
                    require(records.putIfAbsent(record.key, record) == null) {
                        "Compiled resource ${record.key} appears in more than one shard."
                    }
                }
                edges.addAll(compilation.edges)
            }
            val knownRelations = relations.associateBy(RelationContract::id)
            edges.forEach { edge ->
                require(edge.relation in knownRelations) {
                    "Compiled edge uses unknown relation ${edge.relation.value}."
                }
            }
            val decoded =
                records.mapValues { (key, record) ->
                    require(record.value.actualType == record.actualType) {
                        "Compiled resource $key has inconsistent actual type evidence."
                    }
                    val checked =
                        when (val resolution = catalog.resolve(record.actualType.use)) {
                            is Resolution.Ready -> {
                                resolution.value
                            }

                            is Resolution.Invalid -> {
                                error(
                                    "Compiled resource $key has an unresolved actual type: ${resolution.diagnostics}.",
                                )
                            }
                        }
                    val complete =
                        when (val result = checked.complete(record.dataValue)) {
                            is CompletenessResult.Complete -> result.value
                            is CompletenessResult.Unfinished -> error("Compiled resource $key is unfinished at ${result.locations}.")
                            is CompletenessResult.Invalid -> error("Compiled resource $key is invalid: ${result.problems}.")
                        }
                    val binding = bindings.bind(checked)
                    require(binding.provider == record.bindingProvider && binding.signature == record.bindingSignature) {
                        "Compiled resource $key uses a different native binding implementation."
                    }
                    requireNotNull(binding.decode(complete)) {
                        "Compiled resource $key decoded to null."
                    }
                }
            val ownership =
                knownRelations.values
                    .filter { it.ownsResources }
                    .mapTo(linkedSetOf(), RelationContract::id)
            val declared = facts.flatMap { it.types }.distinct()
            val roots = records.values.filter { it.key.context == CompilationContext.Root }
            val exports =
                roots
                    .mapNotNull { record -> (record.export as? CompiledExport.ValueWrapper)?.let { record.key.source to it.value } }
                    .toMap()
            val stored =
                roots
                    .associate { record ->
                        record.key.source to
                            AuthoringRecord(
                                configuration =
                                    TypeSelection(
                                        definition = record.actualType.definition,
                                        arguments =
                                            record.actualType.arguments.mapIndexed {
                                                index,
                                                type,
                                                ->
                                                ChosenArgument(parameter = index, type = type)
                                            },
                                    ),
                                fields = (record.value.payload as? DataValue.RecordWrapper)?.value?.fields.orEmpty(),
                                types = declared.filter { it.id.contentOwner() == record.key.source },
                            )
                    }
            val typeArguments =
                records.mapValues { (_, record) ->
                    record.actualType.arguments.mapNotNull { argument ->
                        (catalog.resolve(argument) as? Resolution.Ready)?.let { bindings.bind(it.value).nativeClass }
                    }
                }
            return CompiledResourceGraph(decoded, edges.toList(), ownership, stored, exports, typeArguments)
        }
    }
}
