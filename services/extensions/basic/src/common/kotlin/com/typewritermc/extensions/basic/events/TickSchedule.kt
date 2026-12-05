package com.typewritermc.extensions.basic.events

/**
 * Which [Tick] subscriptions are due at each server tick. Each subscription counts its ticks from the tick it went live
 * ([opened] after that tick started): it is first due one whole interval later, then every interval, so subscriptions
 * that go live at different ticks spread their load across ticks. One opened before the schedule saw any tick counts
 * from the tick before the first it sees. Any thread; [started] runs once per server tick.
 */
class TickSchedule {
    /** The last tick that started, null before the first. */
    private var current: Long? = null

    /** Each live subscription with the tick it counts from, null until a tick tells which. */
    private val anchors = LinkedHashMap<TickSubscription, Long?>()

    /** [subscription] goes live now: it counts from the tick that started last. */
    @Synchronized
    fun opened(subscription: TickSubscription) {
        anchors[subscription] = current
    }

    /** [subscription] is no longer live; opened again, it counts from its new opening. */
    @Synchronized
    fun closed(subscription: TickSubscription) {
        anchors.remove(subscription)
    }

    /** Server tick [tick] started: the subscriptions due at it, in the order they went live. */
    @Synchronized
    fun started(tick: Long): List<TickSubscription> {
        current = tick
        val due = ArrayList<TickSubscription>()
        for (entry in anchors.entries) {
            val anchor = entry.value ?: (tick - 1).also { entry.setValue(it) }
            val elapsed = tick - anchor
            if (elapsed > 0 && elapsed % entry.key.interval.coerceAtLeast(1) == 0L) due += entry.key
        }
        return due
    }
}
