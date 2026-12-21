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
import skirout.editor.v1.type_catalog.ChosenArgument
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.reflect.KClass

/**
 * Hydrated resource roles and compiled links. [values] keeps records, exports and variable addresses
 * from the same publication. [typeArguments] holds each resource's type arguments as Kotlin classes.
 */
class CompiledResourceGraph private constructor(
    val resources: Map<CompiledResourceKey, Any>,
    val edges: List<CompiledEdge>,
    private val ownershipRelations: Set<RelationId>,
    val values: com.typewritermc.formula.execution.ExecutionRecords,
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

    private val owners =
        edges
            .filter { it.relation in ownershipRelations }
            .groupBy({ it.target }, { it.source })
            .mapValues { (_, sources) -> sources.singleOrNull() }

    /** The owner edges visible to the root records in the shared value graph. */
    val rootOwners: Map<ResourceId, ResourceId> =
        owners
            .mapNotNull { (child, owner) ->
                if (child.context == CompilationContext.Root && owner?.context == CompilationContext.Root) {
                    child.source to owner.source
                } else {
                    null
                }
            }.toMap()

    fun immediateOwner(key: CompiledResourceKey): CompiledResourceKey? = owners[key]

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
            val values =
                com.typewritermc.formula.execution
                    .ExecutionRecords(records.values, facts.flatMap { it.types })
            val typeArguments =
                records.mapValues { (_, record) ->
                    record.actualType.arguments.mapNotNull { argument ->
                        (catalog.resolve(argument) as? Resolution.Ready)?.let { bindings.bind(it.value).nativeClass }
                    }
                }
            return CompiledResourceGraph(
                decoded,
                edges.toList(),
                ownership,
                values,
                typeArguments,
            )
        }
    }
}
