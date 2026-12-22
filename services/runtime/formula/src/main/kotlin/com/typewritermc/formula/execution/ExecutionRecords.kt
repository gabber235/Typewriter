package com.typewritermc.formula.execution

import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.ownsResources
import com.typewritermc.types.relation
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.compiled_content.CompiledResource
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.ChosenArgument
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeSelection

/** Both hosts use the same resource addresses, type arguments and exported paths. */
class ExecutionRecords(
    input: Collection<CompiledResource>,
    types: List<TypeDefinition>,
    edges: Collection<CompiledEdge>,
    relations: Collection<RelationContract>,
) {
    private val ownership = relations.filter { it.ownsResources }.mapTo(hashSetOf()) { it.id }
    private val owners =
        edges
            .asSequence()
            .filter { it.relation in ownership }
            .groupBy({ it.target }, { it.source })
            .mapValues { (_, sources) -> sources.singleOrNull() }

    fun immediateOwner(key: CompiledResourceKey): CompiledResourceKey? = owners[key]

    /** Keep instance edges out of the root lookup, including edges that cross into an instance. */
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
                when (val export = record.export) {
                    is CompiledExport.ValueWrapper -> record.key.source to export.value
                    is CompiledExport.StoredWrapper -> record.key.source to export.value
                    else -> null
                }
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
    val variables = roots.filter { it.export is CompiledExport.StoredWrapper }.mapTo(linkedSetOf()) { it.key.source }
}
