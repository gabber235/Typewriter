package com.typewritermc.formula.values

import com.typewritermc.authoring.append
import com.typewritermc.authoring.of
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.InputTable
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.Row
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Records and what reads them: the realm's view, an engine's applied publication. Value queries ([Evaluate],
 * [FormulasOf], [CheckFormula]) run on any graph whose environment is one, so the realm and an engine share them.
 */
interface ValueSource {
    /** Every record, by resource. [RecordValues] reads its rows from them. */
    val records: Map<ResourceId, AuthoringRecord>

    /**
     * What a value query reads through, built per query run on [reads], so every read lands on the running query: the
     * reader's catalog, its records and values, and how its formulas look names up.
     */
    fun values(reads: QueryReads<ValueSource>): ValueReads
}

/**
 * One node of a stored record without its children: what changes when the node itself changes. A record's fields, a
 * collection's items and a map row's key and value are rows of their own, so an edit changes the rows along its path
 * and no other.
 */
sealed interface ValueShape {
    /** A resource's root: its configured type and the types it declares. */
    data class Root(
        val configuration: TypeSelection,
        val types: List<TypeDefinition>,
    ) : ValueShape

    /** A value held through a nominal wrapper of [type], which sits at the same location as what it wraps. */
    data class Named(
        val type: NamedTypeUse,
        val inner: ValueShape,
    ) : ValueShape

    /** A record, with its field names in order. */
    data class Record(
        val fields: List<String>,
    ) : ValueShape

    /** A list or a set, with its items in order. */
    data class Items(
        val set: Boolean,
        val ids: List<ItemId>,
    ) : ValueShape

    /** A map, with its rows in order. */
    data class Rows(
        val ids: List<ItemId>,
    ) : ValueShape

    /** One row of a map; its key and its value are its children. */
    data object MapEntry : ValueShape

    /** A value without children, as stored. */
    data class Leaf(
        val value: DataValue,
    ) : ValueShape
}

/**
 * Every value of a source's records, one row per node of each record, keyed by its location with item ids in its path.
 * A read of a value follows the rows under its location, so an edit reruns only the readers of what it touched. Reading
 * the rows under a resource walks that resource's record only.
 */
data object RecordValues : InputTable<ValueSource, ValueLocation, ValueShape> {
    override fun path(key: ValueLocation): List<Any> = listOf<Any>(key.resource) + key.path.segments

    override fun read(
        environment: ValueSource,
        key: ValueLocation,
    ): ValueShape? =
        environment.records[key.resource]
            ?.let(Node::Root)
            ?.at(key.path.segments)
            ?.shape()

    override fun readUnder(
        environment: ValueSource,
        prefix: List<Any>,
    ): Map<ValueLocation, ValueShape> {
        val resources = environment.records
        val rows = LinkedHashMap<ValueLocation, ValueShape>()
        if (prefix.isEmpty()) {
            resources.forEach { (id, record) -> Node.Root(record).collect(ValueLocation.of(id), rows) }
            return rows
        }
        val id = prefix.first() as? ResourceId ?: return rows
        val segments = prefix.drop(1).map { it as? PathSegment ?: return rows }
        val node = resources[id]?.let(Node::Root)?.at(segments) ?: return rows
        node.collect(ValueLocation.of(id, ValuePath(segments = segments)), rows)
        return rows
    }
}

/** The part of [RecordValues] a read of this location follows: the rows of its node and of everything below it. */
val ValueLocation.valuePrefix: List<Any> get() = RecordValues.path(this)

/**
 * The rows of [RecordValues] that differ between [before] and [after] of [resource]. It descends only where a node is
 * not the same object on both sides, so an edit that kept the rest of the record costs the path it changed.
 */
fun valueChanges(
    resource: ResourceId,
    before: AuthoringRecord?,
    after: AuthoringRecord?,
): List<InputKey<ValueSource, *>> = changedValueRows(resource, before, after).map { Row(RecordValues, it) }

/** The locations of the rows of [RecordValues] that differ between [before] and [after] of [resource], as [valueChanges] finds them. */
fun changedValueRows(
    resource: ResourceId,
    before: AuthoringRecord?,
    after: AuthoringRecord?,
): List<ValueLocation> {
    val changed = ArrayList<ValueLocation>()
    diff(ValueLocation.of(resource), before?.let(Node::Root), after?.let(Node::Root)) { changed += it }
    return changed
}

private fun diff(
    at: ValueLocation,
    before: Node?,
    after: Node?,
    changed: (ValueLocation) -> Unit,
) {
    if (before != null && after != null && before.same(after)) return
    if (before?.shape() != after?.shape()) changed(at)
    val earlier = before?.children().orEmpty()
    val later = after?.children().orEmpty()
    (earlier.keys + later.keys).forEach { segment -> diff(at.append(segment), earlier[segment], later[segment], changed) }
}

/** A node of a record: its root, a value, or a map row, which is no value but holds a key and a value. */
private sealed interface Node {
    fun shape(): ValueShape

    fun children(): Map<PathSegment, Node>

    /** Whether this is the very same stored object as [other], so nothing below it changed. */
    fun same(other: Node): Boolean

    data class Root(
        val record: AuthoringRecord,
    ) : Node {
        override fun shape(): ValueShape = ValueShape.Root(record.configuration, record.types)

        override fun children(): Map<PathSegment, Node> =
            record.fields.associate {
                PathSegment.createField(name = it.name) to
                    Value(it.value)
            }

        override fun same(other: Node) = other is Root && other.record === record
    }

    data class Value(
        val value: DataValue,
    ) : Node {
        override fun shape(): ValueShape = value.shape()

        override fun children(): Map<PathSegment, Node> =
            when (val unwrapped = value.unwrapped()) {
                is DataValue.RecordWrapper -> {
                    unwrapped.value.fields.associate {
                        PathSegment.createField(
                            name = it.name,
                        ) to Value(it.value)
                    }
                }

                is DataValue.ListValueWrapper -> {
                    unwrapped.value.items.associate { PathSegment.createItem(id = it.id) to Value(it.value) }
                }

                is DataValue.SetValueWrapper -> {
                    unwrapped.value.items.associate { PathSegment.createItem(id = it.id) to Value(it.value) }
                }

                is DataValue.MapValueWrapper -> {
                    unwrapped.value.rows.associate { PathSegment.createItem(id = it.id) to Entry(it) }
                }

                else -> {
                    emptyMap()
                }
            }

        override fun same(other: Node) = other is Value && other.value === value
    }

    data class Entry(
        val row: MapRow,
    ) : Node {
        override fun shape(): ValueShape = ValueShape.MapEntry

        override fun children(): Map<PathSegment, Node> =
            mapOf(
                PathSegment.MAP_KEY to Value(row.key),
                PathSegment.MAP_VALUE to Value(row.value),
            )

        override fun same(other: Node) = other is Entry && other.row === row
    }
}

private fun DataValue.shape(): ValueShape =
    when (this) {
        is DataValue.NamedWrapper -> ValueShape.Named(value.actualType, value.payload.shape())
        is DataValue.RecordWrapper -> ValueShape.Record(value.fields.map { it.name })
        is DataValue.ListValueWrapper -> ValueShape.Items(set = false, ids = value.items.map { it.id })
        is DataValue.SetValueWrapper -> ValueShape.Items(set = true, ids = value.items.map { it.id })
        is DataValue.MapValueWrapper -> ValueShape.Rows(value.rows.map { it.id })
        else -> ValueShape.Leaf(this)
    }

/** What this value holds through every nominal wrapper around it. */
private tailrec fun DataValue.unwrapped(): DataValue = if (this is DataValue.NamedWrapper) value.payload.unwrapped() else this

/** The node [segments] lead to from this one, or null when there is none. */
private fun Node.at(segments: List<PathSegment>): Node? = segments.fold(this as Node?) { node, segment -> node?.children()?.get(segment) }

/** This node and every node below it, each under its location from [at]. */
private fun Node.collect(
    at: ValueLocation,
    rows: MutableMap<ValueLocation, ValueShape>,
) {
    rows[at] = shape()
    children().forEach { (segment, child) -> child.collect(at.append(segment), rows) }
}
