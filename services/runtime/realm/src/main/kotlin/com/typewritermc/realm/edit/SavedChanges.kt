package com.typewritermc.realm.edit

import com.typewritermc.authoring.LocatedPortableValue
import com.typewritermc.authoring.ValueReplacement
import com.typewritermc.authoring.edit.insertionIndex
import com.typewritermc.authoring.edit.itemsOrNull
import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.edit.withItems
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.locate
import com.typewritermc.authoring.mapKey
import com.typewritermc.authoring.mapValue
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.authoring.replace
import com.typewritermc.authoring.unsetField
import com.typewritermc.authoring.writeField
import com.typewritermc.types.actualType
import com.typewritermc.types.fields
import com.typewritermc.types.items
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.rows
import skirout.editor.v1.authoring.MovedItem
import skirout.editor.v1.authoring.PlacedItem
import skirout.editor.v1.authoring.SavedChange
import skirout.editor.v1.authoring.SavedChangeKind
import skirout.editor.v1.authoring.SavedItemsChange
import skirout.editor.v1.authoring.SavedValueChange
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What a commit that turned [before] into [after] changed, each at its stable location. A change sits as deep as both
 * sides have the same shape, so an undo touches only what the commit did. An item that stayed in its list changes at
 * its own location; joining, leaving and moving are changes of the list that name the item.
 */
internal fun savedChanges(
    resource: ResourceId,
    before: AuthoringRecord?,
    after: AuthoringRecord?,
): List<SavedChange> {
    val at = ValueLocation.of(resource)
    if (before == after) return emptyList()
    if (before == null || after == null) {
        return listOf(SavedChange(at = at, change = SavedChangeKind.createResource(before = before, after = after)))
    }
    return buildList {
        if (before.configuration != after.configuration) {
            add(
                SavedChange(
                    at = at,
                    change = SavedChangeKind.createConfiguration(before = before.configuration, after = after.configuration),
                ),
            )
        }
        if (before.types != after.types) {
            add(SavedChange(at = at, change = SavedChangeKind.createTypes(before = before.types, after = after.types)))
        }
        fields(at, DataValue.RecordWrapper(before.payload), DataValue.RecordWrapper(after.payload))
    }
}

private fun MutableList<SavedChange>.value(
    at: ValueLocation,
    before: DataValue?,
    after: DataValue?,
) {
    if (before == after) return
    val was = before?.content()
    val now = after?.content()
    val compared = was != null && now != null && before.wrappers() == after.wrappers() && inside(at, was, now)
    if (!compared) add(SavedChange(at = at, change = SavedChangeKind.createValue(before = before, after = after)))
}

/** Adds what changed inside a value whose shape stayed the same, or returns false when the value changed as a whole. */
private fun MutableList<SavedChange>.inside(
    at: ValueLocation,
    was: DataValue,
    now: DataValue,
): Boolean {
    when {
        was is DataValue.RecordWrapper && now is DataValue.RecordWrapper -> fields(at, was, now)
        was is DataValue.ListValueWrapper && now is DataValue.ListValueWrapper -> items(at, was.items, now.items)
        was is DataValue.SetValueWrapper && now is DataValue.SetValueWrapper -> items(at, was.items, now.items)
        was is DataValue.MapValueWrapper && now is DataValue.MapValueWrapper -> return rows(at, was, now)
        else -> return false
    }
    return true
}

private fun MutableList<SavedChange>.rows(
    at: ValueLocation,
    was: DataValue.MapValueWrapper,
    now: DataValue.MapValueWrapper,
): Boolean {
    if (was.rows.map { it.id } != now.rows.map { it.id }) return false
    was.rows.zip(now.rows).forEach { (earlier, later) ->
        value(at.item(earlier.id).mapKey(), earlier.key, later.key)
        value(at.item(earlier.id).mapValue(), earlier.value, later.value)
    }
    return true
}

private fun MutableList<SavedChange>.fields(
    at: ValueLocation,
    before: DataValue.RecordWrapper,
    after: DataValue.RecordWrapper,
) {
    val was = before.fields.associate { it.name to it.value }
    val now = after.fields.associate { it.name to it.value }
    (was.keys + now.keys).forEach { name -> value(at.field(name), was[name], now[name]) }
}

private fun MutableList<SavedChange>.items(
    at: ValueLocation,
    before: List<ListItem>,
    after: List<ListItem>,
) {
    val was = before.associateBy { it.id }
    val now = after.associateBy { it.id }
    val previous = before.predecessors()
    val next = after.predecessors()
    val deleted = before.filter { it.id !in now }.map { PlacedItem(item = it, after = previous[it.id]) }
    val inserted = after.filter { it.id !in was }.map { PlacedItem(item = it, after = next[it.id]) }
    val ranks = after.withIndex().associate { (index, item) -> item.id to index }
    val stayed = before.filter { it.id in now }
    val settled = longestRising(stayed.map { ranks.getValue(it.id) })
    val moved =
        stayed
            .filter { ranks.getValue(it.id) !in settled }
            .map { MovedItem(item = it.id, before = previous[it.id], after = next[it.id]) }
    if (deleted.isNotEmpty() || inserted.isNotEmpty() || moved.isNotEmpty()) {
        add(SavedChange(at = at, change = SavedChangeKind.createItems(deleted = deleted, inserted = inserted, moved = moved)))
    }
    stayed.forEach { value(at.item(it.id), it.value, now.getValue(it.id).value) }
}

/** The item each item follows, without an entry for the first. */
private fun List<ListItem>.predecessors(): Map<ItemId, ItemId> = zipWithNext { earlier, later -> later.id to earlier.id }.toMap()

/** The values of one longest rising run through [ranks]: the items that kept their order, so only the others moved. */
private fun longestRising(ranks: List<Int>): Set<Int> {
    val tails = ArrayList<Int>()
    val earlier = IntArray(ranks.size) { -1 }
    ranks.forEachIndexed { index, rank ->
        val found = tails.binarySearchBy(rank) { ranks[it] }
        val length = if (found >= 0) found else -found - 1
        if (length > 0) earlier[index] = tails[length - 1]
        if (length == tails.size) tails += index else tails[length] = index
    }
    return generateSequence(tails.lastOrNull()) { index -> earlier[index].takeIf { it >= 0 } }.mapTo(hashSetOf()) { ranks[it] }
}

/** What this value holds through every nominal wrapper around it. */
private tailrec fun DataValue.content(): DataValue = if (this is DataValue.NamedWrapper) payload.content() else this

private fun DataValue?.wrappers() =
    generateSequence(this as? DataValue.NamedWrapper) {
        it.payload as? DataValue.NamedWrapper
    }.map { it.actualType }.toList()

/** What a commit touched, as an undo compares it with what others touched since. */
internal sealed interface Touch {
    /** The value at [at] and everything below it. */
    data class Content(
        val at: ValueLocation,
    ) : Touch

    /** The place of the item at [at] in its list. */
    data class Place(
        val at: ValueLocation,
    ) : Touch

    /** The configuration or declared types of a resource, which its values are read by. */
    data class Declaration(
        val resource: ResourceId,
    ) : Touch
}

/** Whether two commits touched the same thing. A value overlaps every value that holds it or that it holds. */
internal infix fun Touch.overlaps(other: Touch): Boolean =
    when (this) {
        is Touch.Content -> covers(other)
        is Touch.Place -> if (other is Touch.Content) other.covers(this) else this == other
        is Touch.Declaration -> if (other is Touch.Content) other.covers(this) else this == other
    }

private fun Touch.Content.covers(other: Touch): Boolean =
    when (other) {
        is Touch.Content -> at.holds(other.at) || other.at.holds(at)
        is Touch.Place -> at.holds(other.at)
        is Touch.Declaration -> at.path.segments.isEmpty() && at.resource == other.resource
    }

private fun ValueLocation.holds(other: ValueLocation): Boolean =
    resource == other.resource &&
        path.segments.size <= other.path.segments.size &&
        other.path.segments.subList(0, path.segments.size) == path.segments

internal val Touch.location: ValueLocation
    get() =
        when (this) {
            is Touch.Content -> at
            is Touch.Place -> at
            is Touch.Declaration -> ValueLocation.of(resource)
        }

/** What this change wrote. */
internal fun SavedChange.touched(): List<Touch> =
    when (val kind = change) {
        is SavedChangeKind.ResourceWrapper, is SavedChangeKind.ValueWrapper -> {
            listOf(Touch.Content(at))
        }

        is SavedChangeKind.ConfigurationWrapper, is SavedChangeKind.TypesWrapper -> {
            listOf(Touch.Declaration(at.resource))
        }

        is SavedChangeKind.ItemsWrapper -> {
            (kind.value.deleted + kind.value.inserted).map { Touch.Content(at.item(it.item.id)) } +
                kind.value.moved.map { Touch.Place(at.item(it.item)) }
        }

        else -> {
            error("Unknown saved change $kind")
        }
    }

/** What undoing this change relies on: all it wrote, and the place of each item it puts another one back after. */
internal fun SavedChange.reliedOn(): List<Touch> {
    val items = (change as? SavedChangeKind.ItemsWrapper)?.value ?: return touched()
    val anchors = items.deleted.mapNotNull { it.after } + items.moved.mapNotNull { it.before }
    return touched() + anchors.distinct().map { Touch.Place(at.item(it)) }
}

/** The records an undo leaves, or the locations where the saved state is not what the commit left. */
internal sealed interface Reversal {
    data class Differs(
        val at: List<ValueLocation>,
    ) : Reversal

    data class Reversed(
        val resources: Map<ResourceId, AuthoringRecord>,
        val removed: Set<ResourceId>,
    ) : Reversal
}

/**
 * Takes [changes] back out of [saved]. Every fact the changes left is compared first, so nothing is taken back halfway,
 * and what they did not touch stays as it is saved now. A field that was not authored before is unset again, never
 * filled with its default.
 */
internal fun reverse(
    changes: List<SavedChange>,
    saved: Map<ResourceId, AuthoringRecord>,
): Reversal {
    val resources = linkedMapOf<ResourceId, AuthoringRecord>()
    val removed = linkedSetOf<ResourceId>()
    val differs = mutableListOf<ValueLocation>()
    changes.groupBy { it.at.resource }.forEach { (id, own) ->
        val whole = own.firstNotNullOfOrNull { (it.change as? SavedChangeKind.ResourceWrapper)?.value }
        val now = saved[id]
        when {
            whole != null -> {
                if (now != whole.after) differs += ValueLocation.of(id)
                whole.before?.let { resources[id] = it } ?: removed.add(id)
            }

            now == null -> {
                differs += ValueLocation.of(id)
            }

            else -> {
                // Inner values first: an outer change may take away the list or item an inner one sits in.
                resources[id] =
                    own.sortedByDescending { it.at.path.segments.size }.fold(now) { record, change ->
                        record.without(change) ?: record.also { differs += change.at }
                    }
            }
        }
    }
    return if (differs.isEmpty()) Reversal.Reversed(resources, removed) else Reversal.Differs(differs)
}

/** This record with [change] taken back, or null when it does not hold what the change left. */
private fun AuthoringRecord.without(change: SavedChange): AuthoringRecord? =
    when (val kind = change.change) {
        is SavedChangeKind.ConfigurationWrapper -> {
            copy(configuration = kind.value.before).takeIf { configuration == kind.value.after }
        }

        is SavedChangeKind.TypesWrapper -> {
            copy(types = kind.value.before).takeIf { types == kind.value.after }
        }

        is SavedChangeKind.ValueWrapper -> {
            withoutValue(change.at.path, kind.value)
        }

        is SavedChangeKind.ItemsWrapper -> {
            withoutItems(change.at.path, kind.value)
        }

        else -> {
            error("A change of one record cannot be $kind")
        }
    }

private fun AuthoringRecord.withoutValue(
    path: ValuePath,
    change: SavedValueChange,
): AuthoringRecord? {
    val root = DataValue.RecordWrapper(payload)
    if (root.valueAt(path) != change.after) return null
    val before = change.before
    return withRoot(
        when {
            before == null -> root.unsetField(path)
            path.segments.last() is PathSegment.FieldWrapper -> root.writeField(path, before)
            else -> root.replace(path, before)
        },
    )
}

private fun AuthoringRecord.withoutItems(
    path: ValuePath,
    change: SavedItemsChange,
): AuthoringRecord? {
    val root = DataValue.RecordWrapper(payload)
    val list = root.valueAt(path) ?: return null
    val items = list.itemsOrNull() ?: return null
    if (!change.isLeftIn(items)) return null
    val inserted = change.inserted.mapTo(hashSetOf()) { it.item.id }
    val moved = change.moved.associateBy { it.item }
    val moving = items.filter { it.id in moved }.associateBy { it.id }
    val back =
        change.deleted.map { it.item to it.after } +
            moved.values.map { moving.getValue(it.item) to it.before }
    val restored = items.filterNot { it.id in inserted || it.id in moved }.placed(back) ?: return null
    return withRoot(root.replace(path, list.withItems(restored)))
}

/** Whether [items] still holds what this change inserted and moved, and nothing it deleted. */
private fun SavedItemsChange.isLeftIn(items: List<ListItem>): Boolean {
    val present = items.mapTo(hashSetOf()) { it.id }
    return inserted.all { it.item in items } && moved.all { it.item in present } && deleted.none { it.item.id in present }
}

/**
 * This list with each of [items] put back after the item it followed. Several may have stood in a row, so an item waits
 * for the one before it. Null when an item to stand after is gone.
 */
private fun List<ListItem>.placed(items: List<Pair<ListItem, ItemId?>>): List<ListItem>? {
    val result = toMutableList()
    var waiting = items
    while (waiting.isNotEmpty()) {
        val ids = waiting.mapTo(hashSetOf()) { (item) -> item.id }
        val (ready, later) = waiting.partition { (_, after) -> after == null || after !in ids }
        if (ready.isEmpty()) return null
        ready.forEach { (item, after) ->
            val index = insertionIndex(result, after) ?: return null
            result.add(index, item)
        }
        waiting = later
    }
    return result
}

private fun DataValue.valueAt(path: ValuePath): DataValue? = (locate(path) as? LocatedPortableValue.Value)?.value

private fun AuthoringRecord.withRoot(replacement: ValueReplacement): AuthoringRecord? =
    ((replacement as? ValueReplacement.Replaced)?.value as? DataValue.RecordWrapper)?.let { copy(fields = it.value.fields) }
