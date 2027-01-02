package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Entry
import com.typewritermc.elements.EntrySteps
import com.typewritermc.elements.entryInspector
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.CalendarContext
import com.typewritermc.events.CalendarSubscriber
import com.typewritermc.events.Candidate
import com.typewritermc.events.Rule
import com.typewritermc.events.StartsOnServer
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.events.WhenServerOff
import com.typewritermc.expression.literal
import com.typewritermc.formula.Var
import com.typewritermc.identity.Engine
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.invoke
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.time.Recurrence
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/**
 * Runs its changes on the realm at each moment of its [schedule], also while no server runs. They run once for everyone,
 * never for each player. Moments that passed while the realm was down run once, as the last of them. Afterwards it starts
 * its links once, on one server.
 */
@TypewriterType(id = "bec1b2cac5e3423799d30d8430d73109")
@TypewriterDisplay(name = "Calendar Event", description = "Applies changes on a schedule, even when no " +
    "players are online.", icon = "mdi:calendar-sync")
data class CalendarEventEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val schedule: Recurrence,
    override val triggers: List<Link> = emptyList(),
    override val changes: Var<Changes, CalendarContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
    override val server: Engine? = null,
    override val whenOff: WhenServerOff = WhenServerOff.Skip,
) : Linking,
    StartsOnServer,
    CalendarSubscriber

/** The realm ran the entry [subscription] because a moment of its schedule came. */
@TypewriterType(id = "53393642c1f84309a0f45ae434bafca3")
data class CalendarMoment<S : Any>(
    override val subscription: S,
    override val resource: ResourceIdentity<Entry>,
    /** Why the realm refused the changes, or null when it made them. */
    val refused: String? = null,
) : SubscribedEvent<S>

@Rule
suspend fun CalendarMoment<CalendarEventEntry>.start(entry: Candidate<CalendarEventEntry>) {
    entry.follow(refused?.let(::Refused) ?: Committed)
}

object CalendarEventInspector : Authoring {
    val calendarEventSteps =
        CalendarEventEntryDefinition.entryInspector {
            EntrySteps.own {
                schedule {
                    label("Schedule")
                    description(literal("The first run comes after you publish. Each run applies once for everyone."))
                    // No kinds are named, so a schedule another extension adds can be chosen too.
                    polymorphicInput {
                        placeholder("Choose a schedule")
                    }
                }
                chooseServer(server)
                chooseWhenOff(whenOff)
            }
        }
}
