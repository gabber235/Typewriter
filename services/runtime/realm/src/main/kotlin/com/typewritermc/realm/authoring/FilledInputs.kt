package com.typewritermc.realm.authoring

import com.typewritermc.formula.FilledInputDefinition
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.namedUse
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse

/** The field of the link stored as [record] that lists what it fills in, or null when a link of its type fills in nothing. */
internal fun CheckedCatalog.filledListOf(record: DataValue): String? {
    val type = (record as? DataValue.NamedWrapper)?.value?.actualType ?: return null
    val list = StandardTypes.list.namedUse(listOf(FilledInputDefinition.id.use())).use
    return fieldsOf(type.use).entries.firstOrNull { it.value == list }?.key
}

internal fun CheckedCatalog.fieldsOf(type: TypeUse): Map<String, TypeUse> =
    (resolve(type) as? Resolution.Ready)
        ?.value
        ?.schema
        ?.fields
        .orEmpty()
        .associate { it.key to it.type }
