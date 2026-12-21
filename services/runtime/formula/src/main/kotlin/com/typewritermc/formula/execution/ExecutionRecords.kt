package com.typewritermc.formula.execution

import com.typewritermc.types.catalog.contentOwner
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.compiled_content.CompiledResource
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.ChosenArgument
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeSelection

/** Both hosts use the same resource addresses, type arguments and exported paths. */
class ExecutionRecords(input: Collection<CompiledResource>, types: List<TypeDefinition>) {
            private val declared = types.distinct()
            private val roots = input.filter { it.key.context.instancePath.segments.isEmpty() }
            val exports =
                roots
                    .mapNotNull { record ->
                        when (val export = record.export) {
                            is CompiledExport.ValueWrapper -> record.key.source to export.value
                            is CompiledExport.StoredWrapper -> record.key.source to export.value
                            else -> null
                        }
                    }
                    .toMap()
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
