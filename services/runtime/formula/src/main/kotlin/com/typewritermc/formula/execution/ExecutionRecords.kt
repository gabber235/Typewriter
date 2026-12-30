package com.typewritermc.formula.execution

import com.typewritermc.formula.books.BookCopies
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.ownsResources
import com.typewritermc.types.relation
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledResource
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.ChosenArgument
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Both hosts use the same resource addresses, type arguments and exported paths, and the same [copies] of what is in
 * reusable books, which [catalog] tells apart. [imports] says which other books each book can use.
 */
class ExecutionRecords(
    input: Collection<CompiledResource>,
    types: List<TypeDefinition>,
    edges: Collection<CompiledEdge>,
    relations: Collection<RelationContract>,
    catalog: CheckedCatalog,
    imports: Map<ResourceId, Collection<ResourceId>>,
) {
    private val ownership = relations.filter { it.ownsResources }.mapTo(hashSetOf()) { it.id }
    private val owners =
        edges
            .asSequence()
            .filter { it.relation in ownership }
            .groupBy({ it.target }, { it.source })
            .mapValues { (_, sources) -> sources.singleOrNull() }

    /** What owns the resource with this [key], in the same copy. */
    fun immediateOwner(key: CompiledResourceKey): CompiledResourceKey? = rootOwners[key.source]?.let { key.copy(source = it) }

    /** What owns each resource. A publication holds every book once, so the copies of one resource share its owner. */
    val rootOwners =
        owners
            .mapNotNull { (child, owner) ->
                if (owner != null &&
                    child.context.instancePath.segments
                        .isEmpty() &&
                    owner.context.instancePath.segments
                        .isEmpty()
                ) {
                    child.source to owner.source
                } else {
                    null
                }
            }.toMap()

    private val declared = types.distinct()
    private val roots =
        input.filter {
            it.key.context.instancePath.segments
                .isEmpty()
        }
    val exports =
        roots
            .mapNotNull { record ->
                record.export?.let { record.key.source to it }
            }.toMap()
    val records =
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

    /** The copies that uses of reusable books make of these resources. */
    val copies = BookCopies(records, rootOwners, catalog, imports)
}
