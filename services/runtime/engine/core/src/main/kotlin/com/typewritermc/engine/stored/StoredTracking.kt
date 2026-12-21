package com.typewritermc.engine.stored

import com.typewritermc.events.EventKey
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.stored.Because
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.stored.transition
import skirout.editor.v1.stored.StoredPlace

/** Keeps the last complete observation through reconnects and pending recomputations. */
internal class StoredTracking {
    private val seen = mutableMapOf<EventKey<StoredSubscription>, Map<StoredPlace, Stored>>()

    fun advance(
        key: EventKey<StoredSubscription>,
        codec: StoredCodec,
        view: StoredView,
        queries: Set<StoredPlace>,
    ): List<SubscribedEvent<StoredSubscription>> {
        if (!view.canPredict(StoredDemand(places = queries))) return emptyList()
        val rows = view.values.filterKeys { row -> queries.any { covers(it, row) } }.mapValues { codec.record(it.value) }
        val previous = seen.put(key, rows)
        val because = if (previous == null) Because.Tracking else Because.Value
        return (previous.orEmpty().keys + rows.keys).mapNotNull { address ->
            key.subscription.transition(key.subject, previous?.get(address), rows[address], because)
        }
    }

    fun close(key: EventKey<StoredSubscription>) =
        seen
            .remove(key)
            .orEmpty()
            .values
            .mapNotNull { key.subscription.transition(key.subject, it, null, Because.Tracking) }
}

/** One subscription compares confirmed values across refreshes and never fires on first observation. */
internal class VariableTracking {
    private var started = false
    private var value: skirout.editor.v1.type_catalog.DataValue? = null

    fun changed(
        place: StoredPlace,
        view: StoredView,
    ): Boolean {
        if (!view.canPredict(StoredDemand(places = setOf(place)))) return false
        val next = view.values[place]
        val changed = started && next != value
        started = true
        value = next
        return changed
    }
}
