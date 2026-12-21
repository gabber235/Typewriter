package com.typewritermc.formula.values

import com.typewritermc.authoring.of
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.types.named
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

/** The declaration containing a fallback and its location relative to that declaration. */
data class ConfigurationFallback(
    val owner: NamedTypeUse,
    val at: ValueLocation,
    val stored: Pair<TypeUse, DataValue>,
)

/** Prefer an enclosing default record. A patch can also open a child whose parent declares no default. */
data class ConfigurationDefault(
    val style: NamedTypeUse,
    val location: ValueLocation,
) : Query<ValueSource, ConfigurationFallback?> {
    context(reads: QueryReads<ValueSource>)
    override fun compute(): ConfigurationFallback? {
        val catalog = valuesOf(reads).catalog
        var owner = style
        var record = AuthoringRecord.of(TypeSelection.of(owner))
        val segments = location.path.segments
        var start = 0
        for (end in 1..segments.size) {
            val path = ValuePath(segments = segments.subList(start, end))
            val stored = record.storedAt(location.resource, path, catalog) ?: return null
            if (end == segments.size) return ConfigurationFallback(owner, location.copy(path = path), stored)
            if (stored.second == DataValue.UNFILLED) {
                owner = stored.first.named ?: return null
                record = AuthoringRecord.of(TypeSelection.of(owner))
                start = end
            }
        }
        return null
    }
}
