package com.typewritermc.authoring

import com.typewritermc.types.StandardTypes
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.field
import com.typewritermc.types.fields
import com.typewritermc.types.items
import com.typewritermc.types.listValue
import com.typewritermc.types.mapValue
import com.typewritermc.types.named
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.rows
import com.typewritermc.types.setValue
import com.typewritermc.types.unknownVariant
import com.typewritermc.types.with
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

sealed interface LocatedPortableValue {
    data class Value(
        val value: DataValue,
    ) : LocatedPortableValue

    data class Row(
        val row: MapRow,
    ) : LocatedPortableValue

    data class Missing(
        val traversed: ValuePath,
    ) : LocatedPortableValue

    data class Invalid(
        val traversed: ValuePath,
        val code: String,
    ) : LocatedPortableValue
}

sealed interface StructuralStep {
    val at: ValuePath

    data class Form(
        override val at: ValuePath,
    ) : StructuralStep

    data class Membership(
        override val at: ValuePath,
    ) : StructuralStep
}

data class LocatedValueNode(
    val path: ValuePath,
    val value: DataValue,
)

sealed interface ValueReplacement {
    data class Replaced(
        val value: DataValue,
    ) : ValueReplacement

    data class Unavailable(
        val at: ValuePath,
    ) : ValueReplacement
}

private const val MAXIMUM_VALUE_DEPTH = 512

private data class ValueVisit(
    val path: ValuePath,
    val value: DataValue,
    val depth: Int,
)

/**
 * Reads an identity based path through nominal wrappers, reporting structural observations for dependency tracking.
 * A map item selects a row; a following key or value segment selects that row's content. Missing content remains
 * distinct from traversing a value of the wrong form.
 */
fun DataValue.locate(
    path: ValuePath,
    onStep: (StructuralStep) -> Unit = {},
): LocatedPortableValue = walkPath(path, onStep) { null }

/** Follow declared defaults only at absent fields. Keep observing the path through any supplied parent. */
fun AuthoringRecord.locateEffective(
    location: ValueLocation,
    catalog: CheckedCatalog,
    onStep: (StructuralStep) -> Unit = {},
): LocatedPortableValue {
    val result =
        DataValue.RecordWrapper(payload).walkPath(location.path, onStep) { missing ->
            typedAt(location.resource, missing, catalog)?.value?.takeUnless { it == DataValue.UNFILLED }
        }
    // Collection items replace as a unit. Resolving their enclosing type here can reenter a bind that reads them.
    if (location.path.segments.lastOrNull() !is PathSegment.FieldWrapper) return result
    val value = (result as? LocatedPortableValue.Value)?.value as? DataValue.NamedWrapper ?: return result
    if (value.payload !is DataValue.RecordWrapper) return result
    return typedAt(location.resource, location.path, catalog)?.let { LocatedPortableValue.Value(it.value) } ?: result
}

private inline fun DataValue.walkPath(
    path: ValuePath,
    onStep: (StructuralStep) -> Unit,
    fallback: (ValuePath) -> DataValue?,
): LocatedPortableValue {
    var at = ValuePath.root
    var node: LocatedPortableValue = LocatedPortableValue.Value(this)
    for (segment in path.segments) {
        onStep(StructuralStep.Form(at))
        if (segment is PathSegment.ItemWrapper) onStep(StructuralStep.Membership(at))
        val child = node.child(segment, at)
        node =
            when {
                child is LocatedPortableValue.Invalid -> return child
                child !is LocatedPortableValue.Missing -> child
                segment !is PathSegment.FieldWrapper -> return child
                (node.unwrap(at) as? LocatedPortableValue.Value)?.value !is DataValue.RecordWrapper -> return child
                else -> LocatedPortableValue.Value(fallback(child.traversed) ?: return child)
            }
        at = at.append(segment)
    }
    return node
}

/** Visits the root and its contents, preserving nominal wrappers at the same path and map key and value branches. */
fun DataValue.descendants(): Sequence<LocatedValueNode> =
    sequence {
        val pending = ArrayDeque<ValueVisit>()
        pending.addLast(ValueVisit(ValuePath.root, this@descendants, 0))
        while (pending.isNotEmpty()) {
            val visit = pending.removeLast()
            require(visit.depth <= MAXIMUM_VALUE_DEPTH) { "Portable value depth limit exceeded." }
            yield(LocatedValueNode(visit.path, visit.value))
            val children =
                when (val value = visit.value) {
                    is DataValue.NamedWrapper -> {
                        listOf(LocatedValueNode(visit.path, value.payload))
                    }

                    is DataValue.RecordWrapper -> {
                        value.fields.map { field ->
                            LocatedValueNode(visit.path.append(PathSegment.createField(name = field.name)), field.value)
                        }
                    }

                    is DataValue.ListValueWrapper -> {
                        value.items.map { item ->
                            LocatedValueNode(visit.path.append(PathSegment.createItem(id = item.id)), item.value)
                        }
                    }

                    is DataValue.SetValueWrapper -> {
                        value.items.map { item ->
                            LocatedValueNode(visit.path.append(PathSegment.createItem(id = item.id)), item.value)
                        }
                    }

                    is DataValue.MapValueWrapper -> {
                        value.rows.flatMap { row ->
                            val item = visit.path.append(PathSegment.createItem(id = row.id))
                            listOf(
                                LocatedValueNode(item.append(PathSegment.MAP_KEY), row.key),
                                LocatedValueNode(item.append(PathSegment.MAP_VALUE), row.value),
                            )
                        }
                    }

                    else -> {
                        emptyList()
                    }
                }
            children.asReversed().forEach { child ->
                pending.addLast(ValueVisit(child.path, child.value, visit.depth + 1))
            }
        }
    }

/** Replaces an existing value while preserving enclosing wrappers and collection identities. */
fun DataValue.replace(
    path: ValuePath,
    value: DataValue,
): ValueReplacement =
    rewrite(path.segments, 0, Change.Replace(value))
        ?.let(ValueReplacement::Replaced)
        ?: ValueReplacement.Unavailable(path)

/** Allows insertion of a terminal record field, but requires every parent and collection item to already exist. */
fun DataValue.writeField(
    path: ValuePath,
    value: DataValue,
): ValueReplacement =
    rewrite(path.segments, 0, Change.Set(value))
        ?.let(ValueReplacement::Replaced)
        ?: ValueReplacement.Unavailable(path)

/** What [segment] leads to from this node at [at], read through nominal wrappers: one step of [locate]. */
internal fun LocatedPortableValue.child(
    segment: PathSegment,
    at: ValuePath,
): LocatedPortableValue =
    when (val node = unwrap(at)) {
        is LocatedPortableValue.Invalid -> node
        else -> node.readChild(segment, at)
    }

private fun LocatedPortableValue.unwrap(at: ValuePath): LocatedPortableValue {
    var node = this
    var depth = 0
    while (node is LocatedPortableValue.Value && node.value is DataValue.NamedWrapper) {
        if (++depth > MAXIMUM_VALUE_DEPTH) return LocatedPortableValue.Invalid(at, "value_depth_limit")
        node = LocatedPortableValue.Value(node.value.payload)
    }
    return node
}

private fun LocatedPortableValue.readChild(
    segment: PathSegment,
    at: ValuePath,
): LocatedPortableValue {
    val next = at.append(segment)
    val value = (this as? LocatedPortableValue.Value)?.value
    return when (segment) {
        is PathSegment.FieldWrapper -> {
            when (value) {
                DataValue.UNFILLED,
                DataValue.NULL,
                -> {
                    LocatedPortableValue.Missing(next)
                }

                is DataValue.RecordWrapper -> {
                    value
                        .field(segment.name)
                        ?.let(LocatedPortableValue::Value)
                        ?: LocatedPortableValue.Missing(next)
                }

                else -> {
                    LocatedPortableValue.Invalid(at, "expected_record")
                }
            }
        }

        is PathSegment.ItemWrapper -> {
            when (value) {
                is DataValue.ListValueWrapper -> {
                    value.items
                        .singleOrNull { it.id == segment.id }
                        ?.let { LocatedPortableValue.Value(it.value) }
                        ?: LocatedPortableValue.Missing(next)
                }

                is DataValue.SetValueWrapper -> {
                    value.items
                        .singleOrNull { it.id == segment.id }
                        ?.let { LocatedPortableValue.Value(it.value) }
                        ?: LocatedPortableValue.Missing(next)
                }

                is DataValue.MapValueWrapper -> {
                    value.rows
                        .singleOrNull { it.id == segment.id }
                        ?.let(LocatedPortableValue::Row)
                        ?: LocatedPortableValue.Missing(next)
                }

                else -> {
                    LocatedPortableValue.Missing(next)
                }
            }
        }

        PathSegment.MAP_KEY -> {
            if (this is LocatedPortableValue.Row) {
                LocatedPortableValue.Value(row.key)
            } else {
                LocatedPortableValue.Invalid(at, "expected_map_row")
            }
        }

        PathSegment.MAP_VALUE -> {
            if (this is LocatedPortableValue.Row) {
                LocatedPortableValue.Value(row.value)
            } else {
                LocatedPortableValue.Invalid(at, "expected_map_row")
            }
        }

        else -> {
            unknownVariant(segment)
        }
    }
}

/**
 * A leaf edit keeps only the authored branch. Missing parents may follow an existing record
 * default, but an absent collection item or an explicit null never creates a new branch.
 */
fun AuthoringRecord.editField(
    location: ValueLocation,
    catalog: CheckedCatalog,
    replacement: DataValue?,
): ValueReplacement {
    val path = location.path
    val root = DataValue.RecordWrapper(payload)
    if (replacement != null) return writeThroughDefaults(root, location, catalog, replacement)
    val removed = root.unsetField(path)
    if (removed !is ValueReplacement.Replaced || removed.value == root) return removed
    var value = removed.value
    for (length in path.segments.lastIndex downTo 1) {
        val parent = ValuePath(segments = path.segments.take(length))
        if (parent.segments.last() !is PathSegment.FieldWrapper) break
        value = pruneParent(value, location.copy(path = parent), catalog) ?: break
    }
    return ValueReplacement.Replaced(value)
}

private fun AuthoringRecord.writeThroughDefaults(
    root: DataValue.RecordWrapper,
    location: ValueLocation,
    catalog: CheckedCatalog,
    replacement: DataValue,
): ValueReplacement {
    val path = location.path
    var current = root
    while (true) {
        val written = current.writeField(path, replacement)
        if (written is ValueReplacement.Replaced) return written
        val missing = (current.locate(path) as? LocatedPortableValue.Missing)?.traversed ?: return written
        if (missing == path || missing.segments.lastOrNull() !is PathSegment.FieldWrapper) return written
        val parent = copy(fields = current.fields).typedAt(location.resource, missing, catalog) ?: return written
        // A nested patch has a known concrete shape even though it deliberately declares no fallback.
        val type =
            parent.declared.named?.takeIf { it.definition == StandardTypes.Patch.id }
                ?: (parent.value as? DataValue.NamedWrapper)?.takeIf { it.payload is DataValue.RecordWrapper }?.actualType
                ?: return written
        val empty = DataValue.named(type, DataValue.record())
        current = (current.writeField(missing, empty) as? ValueReplacement.Replaced)?.value as? DataValue.RecordWrapper ?: return written
    }
}

private fun AuthoringRecord.pruneParent(
    root: DataValue,
    parent: ValueLocation,
    catalog: CheckedCatalog,
): DataValue? {
    val located = root.locate(parent.path) as? LocatedPortableValue.Value ?: return null
    val current = located.value as? DataValue.NamedWrapper ?: return null
    if ((current.payload as? DataValue.RecordWrapper)?.fields?.isEmpty() != true) return null
    val pruned = (root.unsetField(parent.path) as? ValueReplacement.Replaced)?.value as? DataValue.RecordWrapper ?: return null
    if (current.actualType.definition == StandardTypes.Patch.id) {
        val enclosing = ValuePath(segments = parent.path.segments.dropLast(1))
        val owner = (root.locate(enclosing) as? LocatedPortableValue.Value)?.value as? DataValue.NamedWrapper
        if (owner?.actualType?.definition == StandardTypes.Patch.id) return pruned
    }
    val lower = copy(fields = pruned.fields).typedAt(parent.resource, parent.path, catalog)?.value as? DataValue.NamedWrapper ?: return null
    return pruned.takeIf { lower.actualType == current.actualType && lower.payload is DataValue.RecordWrapper }
}

/** Remove a stored field. Its parent and any enclosing collection items retain their identities. */
fun DataValue.unsetField(path: ValuePath): ValueReplacement =
    rewrite(path.segments, 0, Change.Unset)
        ?.let(ValueReplacement::Replaced)
        ?: ValueReplacement.Unavailable(path)

/** Takes out a stored field, or a collection item with whatever it holds. Every other item keeps its identity. */
fun DataValue.remove(path: ValuePath): ValueReplacement =
    rewrite(path.segments, 0, Change.Remove)
        ?.let(ValueReplacement::Replaced)
        ?: ValueReplacement.Unavailable(path)

private sealed interface Change {
    class Replace(
        val value: DataValue,
    ) : Change

    class Set(
        val value: DataValue,
    ) : Change

    data object Unset : Change

    data object Remove : Change
}

private fun DataValue.rewrite(
    path: List<PathSegment>,
    depth: Int,
    change: Change,
): DataValue? {
    if (depth > MAXIMUM_VALUE_DEPTH) return null
    if (path.isEmpty()) {
        return when (change) {
            is Change.Replace -> change.value
            is Change.Set -> change.value
            Change.Unset, Change.Remove -> null
        }
    }
    if (this is DataValue.NamedWrapper) return DataValue.named(actualType, payload.rewrite(path, depth + 1, change) ?: return null)
    val tail = path.drop(1)
    return when (val segment = path.first()) {
        is PathSegment.FieldWrapper -> {
            val record = this as? DataValue.RecordWrapper ?: return null
            val previous = record.field(segment.name)
            if (tail.isEmpty()) {
                when (change) {
                    Change.Unset, Change.Remove -> return if (previous == null) {
                        record
                    } else {
                        DataValue.RecordWrapper(
                            record.value.copy(fields = record.value.fields.filterNot { it.name == segment.name }),
                        )
                    }

                    is Change.Set -> return DataValue.RecordWrapper(record.value.with(segment.name, change.value))

                    is Change.Replace -> Unit
                }
            }
            val changed = previous?.rewrite(tail, depth + 1, change)
            DataValue.RecordWrapper(record.value.with(segment.name, changed ?: return null))
        }

        is PathSegment.ItemWrapper if tail.isEmpty() && change == Change.Remove -> {
            withoutItem(segment.id)
        }

        is PathSegment.ItemWrapper -> {
            when (this) {
                is DataValue.ListValueWrapper -> {
                    DataValue.listValue(items.rewriteItem(segment.id, tail, depth + 1, change) ?: return null)
                }

                is DataValue.SetValueWrapper -> {
                    DataValue.setValue(items.rewriteItem(segment.id, tail, depth + 1, change) ?: return null)
                }

                is DataValue.MapValueWrapper -> {
                    val index = rows.indexOfFirst { it.id == segment.id }
                    if (index < 0) return null
                    val row = rows[index]
                    val changed =
                        when (tail.firstOrNull()) {
                            PathSegment.MAP_KEY -> row.copy(key = row.key.rewrite(tail.drop(1), depth + 1, change) ?: return null)
                            PathSegment.MAP_VALUE -> row.copy(value = row.value.rewrite(tail.drop(1), depth + 1, change) ?: return null)
                            else -> return null
                        }
                    DataValue.mapValue(rows.toMutableList().also { it[index] = changed })
                }

                else -> {
                    null
                }
            }
        }

        PathSegment.MAP_KEY,
        PathSegment.MAP_VALUE,
        -> {
            null
        }

        else -> {
            unknownVariant(segment)
        }
    }
}

private fun DataValue.withoutItem(id: ItemId): DataValue? =
    when (this) {
        is DataValue.ListValueWrapper -> DataValue.listValue(items.filterNot { it.id == id })
        is DataValue.SetValueWrapper -> DataValue.setValue(items.filterNot { it.id == id })
        is DataValue.MapValueWrapper -> DataValue.mapValue(rows.filterNot { it.id == id })
        else -> null
    }

private fun List<ListItem>.rewriteItem(
    id: ItemId,
    tail: List<PathSegment>,
    depth: Int,
    change: Change,
): List<ListItem>? {
    val index = indexOfFirst { it.id == id }
    if (index < 0) return null
    val changed = this[index].value.rewrite(tail, depth, change) ?: return null
    return toMutableList().also { it[index] = this[index].copy(value = changed) }
}
