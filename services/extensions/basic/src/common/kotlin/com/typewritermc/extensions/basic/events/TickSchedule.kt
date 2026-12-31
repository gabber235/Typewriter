package com.typewritermc.extensions.basic.events

import com.typewritermc.events.EventKey

/**
 * Which [Tick]s are due at each server tick. Each key counts its ticks from the tick its demand opened: it is first due one
 * whole interval later, then every interval, so keys that open at different ticks spread their load across ticks. One
 * opened before the schedule saw any tick counts from the tick before the first it sees. A key keeps its count while its
 * interval stays the same, whatever else of its entry changes. Any thread; [started] runs once per server tick.
 */
class TickSchedule {
    /** The last tick that started, null before the first. */
    private var current: Long? = null

    private val counting = LinkedHashMap<EventKey, Counting>()

    /** A [subscription] with the tick it counts [from], null until a tick tells which. */
    private class Counting(
        val subscription: TickSubscription,
        var from: Long?,
    )

    /** What the source serves changed, as [com.typewritermc.events.Serving.changed] says. */
    @Synchronized
    fun changed(
        toServe: Map<EventKey, TickSubscription>,
        closed: Set<EventKey>,
    ) {
        counting -= closed
        toServe.forEach { (key, subscription) ->
            val before = counting[key]?.takeIf { it.subscription.interval == subscription.interval }
            counting[key] = Counting(subscription, if (before == null) current else before.from)
        }
    }

    /** Server tick [tick] started: the ticks due at it, in the order their keys opened. */
    @Synchronized
    fun started(tick: Long): List<Tick<*>> {
        current = tick
        return counting.mapNotNull { (key, counting) ->
            val from = counting.from ?: (tick - 1).also { counting.from = it }
            val elapsed = tick - from
            val isDue = elapsed > 0 && elapsed % counting.subscription.interval.coerceAtLeast(1) == 0L
            if (isDue) Tick(counting.subscription, key.resource) else null
        }
    }
}
