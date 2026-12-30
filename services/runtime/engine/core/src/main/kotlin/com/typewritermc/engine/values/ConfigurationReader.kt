package com.typewritermc.engine.values

import com.typewritermc.authoring.append
import com.typewritermc.authoring.field
import com.typewritermc.events.ConfigurationRoot
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.formula.check.readType
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.values.ConfigurationCursor
import com.typewritermc.formula.values.ConfigurationDefault
import com.typewritermc.formula.values.ConfigurationSources
import com.typewritermc.formula.values.fieldType
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.InstancePath
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

context(values: QueryReads<EngineState>)
private fun ConfigurationRoot.cursor(path: ValuePath): ConfigurationCursor {
    val publication = values.read(AppliedContent).values ?: throw FormulaReadException("No publication is active.")
    val section = publication.configurations ?: throw FormulaReadException("No configurations section is published.")
    val id = publication.slots[slot] ?: throw FormulaReadException("This configuration use is not in the active catalog.")
    val copy = entry?.resource
    val subject = copy?.resource?.toSkir() ?: section
    val sources = ConfigurationSources(section, slot.style.use, subject, copy?.path ?: InstancePath())
    return ConfigurationCursor(sources, id, path)
}

context(values: QueryReads<EngineState>)
private fun ConfigurationRoot.fallback(cursor: ConfigurationCursor) =
    values.read(ConfigurationDefault(slot.style, ValueLocation(resource = cursor.sources.section, path = cursor.field)))

context(values: QueryReads<EngineState>)
internal fun ConfigurationRoot.storedField(path: ValuePath): DataValue? {
    val cursor = cursor(path)
    val source = values.read(cursor) ?: return fallback(cursor)?.stored?.second
    val stored = values.read(StoredAt(source.at))?.second ?: return null
    if (source.projection.segments.isEmpty()) return stored
    val actual = (stored as? DataValue.NamedWrapper)?.value?.actualType
    val parent = if (actual?.definition == VarValueDefinition.id) source.at.field("value") else source.at
    return values.read(StoredAt(parent.append(source.projection)))?.second
}

context(values: QueryReads<EngineState>)
internal fun ConfigurationRoot.field(
    path: ValuePath,
    facts: QueryReads<EngineState>,
): FieldRead {
    val cursor = cursor(path)
    val source = facts.read(cursor)
    val fallback = if (source == null) fallback(cursor) else null
    val at = source?.at ?: fallback?.at ?: throw FormulaReadException("No configuration field $path.")
    val stored = fallback?.stored ?: facts.read(StoredAt(at))
    val declared = stored?.first ?: throw FormulaReadException("No declaration for configuration field $path.")
    val projection = source?.projection?.segments.orEmpty()
    val result =
        if (projection.isEmpty()) {
            declared
        } else {
            val parent = valuesOf(values).catalog.resolve(readType(declared)) as? Resolution.Ready
            parent?.value?.fieldType(projection) ?: throw FormulaReadException("Cannot project $path from $at.")
        }
    val owner = entry?.resource?.resource?.value ?: "realm configuration"
    return FieldRead(at, result, owner, cursor, fallback?.owner)
}
