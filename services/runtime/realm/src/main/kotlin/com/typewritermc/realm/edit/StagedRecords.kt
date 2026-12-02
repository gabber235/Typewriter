package com.typewritermc.realm.edit

import com.typewritermc.realm.authoring.AuthoringView
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.kernel.v1.resource_id.ResourceId
import java.util.Collections
import java.util.function.BiFunction

/**
 * One operation's staged state: [records], which the planner writes in place, and [view], the staged view of them. Each
 * read of [view] after a write makes the next staged view from the records written since ([AuthoringView.next]), so
 * views staged in a row share one graph that advances by what the writes changed.
 */
internal class StagedRecords(
    start: AuthoringView,
) {
    private val inner = start.resources.toMutableMap()
    private val written = linkedSetOf<ResourceId>()
    private var latest = start

    /** The staged records; every write is noted, so [view] knows what changed. */
    val records: MutableMap<ResourceId, AuthoringRecord> = WrittenRecords(inner, written)

    /** The staged view of [records]. */
    val view: AuthoringView
        get() {
            if (written.isNotEmpty()) {
                val upserts = written.mapNotNull { id -> inner[id]?.takeIf { it !== latest.resources[id] }?.let { id to it } }.toMap()
                val removed = written.filterTo(linkedSetOf()) { it !in inner && it in latest.resources }
                written.clear()
                latest = latest.next(upserts, removed)
            }
            return latest
        }

    /** Puts [records] and [view] back to [earlier], a view this staged state had. */
    fun reset(earlier: AuthoringView) {
        inner.clear()
        inner.putAll(earlier.resources)
        written.clear()
        latest = earlier
    }
}

/** [inner] with each key a write touches added to [written]. */
private class WrittenRecords(
    private val inner: MutableMap<ResourceId, AuthoringRecord>,
    private val written: MutableSet<ResourceId>,
) : MutableMap<ResourceId, AuthoringRecord> by inner {
    override fun put(
        key: ResourceId,
        value: AuthoringRecord,
    ): AuthoringRecord? {
        written += key
        return inner.put(key, value)
    }

    override fun remove(key: ResourceId): AuthoringRecord? {
        written += key
        return inner.remove(key)
    }

    override fun putAll(from: Map<out ResourceId, AuthoringRecord>) {
        written += from.keys
        inner.putAll(from)
    }

    override fun replaceAll(function: BiFunction<in ResourceId, in AuthoringRecord, out AuthoringRecord>) {
        inner.replaceAll { id, record -> function.apply(id, record).also { if (it !== record) written += id } }
    }

    override fun clear() {
        written += inner.keys
        inner.clear()
    }

    override val keys: MutableSet<ResourceId> get() = Collections.unmodifiableSet(inner.keys)

    override val values: MutableCollection<AuthoringRecord> get() = Collections.unmodifiableCollection(inner.values)

    override val entries: MutableSet<MutableMap.MutableEntry<ResourceId, AuthoringRecord>>
        get() = Collections.unmodifiableMap(inner).entries
}
