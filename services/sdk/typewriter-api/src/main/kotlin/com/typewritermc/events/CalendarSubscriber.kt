package com.typewritermc.events

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Entry
import com.typewritermc.formula.Var
import com.typewritermc.stored.Changes
import com.typewritermc.time.Recurrence

/**
 * An entry the realm runs once for each moment of its [schedule], whether or not a player is there to see it. After the
 * realm was down, or while an earlier run is not done, only the last moment that passed is run.
 */
interface CalendarSubscriber : Entry {
    val schedule: Recurrence
    val changes: Var<Changes, CalendarContext>
}

/** What a creator starts from when adding an entry that runs on a schedule. */
object CalendarSubscriberAuthoring : Authoring {
    val subscriber = CalendarSubscriberDefinition.rules { changes { initialize { Changes.NONE } } }
}
