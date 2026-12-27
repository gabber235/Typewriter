package com.typewritermc.engine.runtime

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.complete
import com.typewritermc.elements.Cue
import com.typewritermc.elements.Element
import com.typewritermc.engine.dataValue
import com.typewritermc.formula.execution.ExecutionRecords
import com.typewritermc.library.Page
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.relation
import com.typewritermc.types.use
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledResource
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.compiled_content.RuntimeCompilationFacts
import kotlin.reflect.KClass

/**
 * Hydrated resource roles and compiled links. [values] keeps records, exports and variable addresses
 * from the same publication. [types] holds the type each resource was published with, and [typeArguments] its type
 * arguments as Kotlin classes.
 */
class CompiledResourceGraph private constructor(
    val resources: Map<CompiledResourceKey, Any>,
    val edges: List<CompiledEdge>,
    val values: ExecutionRecords,
    val types: Map<CompiledResourceKey, CheckedType>,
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

    fun immediateOwner(key: CompiledResourceKey): CompiledResourceKey? = values.immediateOwner(key)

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
            val records = facts.recordsByKey()
            val edges = facts.flatMapTo(linkedSetOf()) { it.edges }
            val knownRelations = relations.associateBy(RelationContract::id)
            edges.forEach { edge ->
                require(edge.relation in knownRelations) {
                    "Compiled edge uses unknown relation ${edge.relation.value}."
                }
            }
            val types = linkedMapOf<CompiledResourceKey, CheckedType>()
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
                    types[key] = checked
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
            val values = ExecutionRecords(records.values, facts.flatMap { it.types }, edges, relations)
            val typeArguments =
                records.mapValues { (_, record) ->
                    record.actualType.arguments.mapNotNull { argument ->
                        (catalog.resolve(argument) as? Resolution.Ready)?.let { bindings.bind(it.value).nativeClass }
                    }
                }
            return CompiledResourceGraph(
                decoded,
                edges.toList(),
                values,
                types,
                typeArguments,
            )
        }
    }
}

/** Every published resource by its key. Each shard holds its own root, and no resource is in two shards. */
internal fun List<RuntimeCompilationFacts>.recordsByKey(): Map<CompiledResourceKey, CompiledResource> {
    val records = linkedMapOf<CompiledResourceKey, CompiledResource>()
    forEach { compilation ->
        require(compilation.resources.any { it.key == compilation.root }) {
            "Compiled Page root is absent from its shard."
        }
        compilation.resources.forEach { record ->
            require(records.putIfAbsent(record.key, record) == null) {
                "Compiled resource ${record.key} appears in more than one shard."
            }
        }
    }
    return records
}
