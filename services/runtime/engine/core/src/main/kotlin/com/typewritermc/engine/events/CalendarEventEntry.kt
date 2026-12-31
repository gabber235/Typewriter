package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.PlacementSdkProvider
import com.typewritermc.discovery.Authoring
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
import com.typewritermc.identity.InstancePath
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.time.Recurrence
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/**
 * Runs its changes on the realm at each moment of its [schedule], also while no server runs. They run once for everyone,
 * never for each player. Moments that passed while the realm was down run once, as the last of them. Afterwards it starts
 * its links once, on one server.
 */
@TypewriterType(id = "bec1b2cac5e3423799d30d8430d73109")
@TypewriterDisplay(name = "Calendar Event", description = "Changes something on a schedule, again and again.", icon = "mdi:calendar-sync")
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
    override val resource: ResourceId,
    /** Why the realm refused the changes, or null when it made them. */
    val refused: String? = null,
    override val path: InstancePath = InstancePath(),
) : SubscribedEvent<S>,
    OfEntry

@Rule
suspend fun CalendarMoment<CalendarEventEntry>.start(entry: Candidate<CalendarEventEntry>) {
    entry.follow(refused?.let(::Refused) ?: Committed)
}

object CalendarEventInspector : Authoring {
    val calendarEventView =
        CalendarEventEntryDefinition.presentation {
            name()
            schedule {
                label("Schedule")
                description(literal("When the changes run, again and again."))
                // No kinds are named, so a schedule another extension adds can be chosen too.
                polymorphicInput {
                    placeholder("Choose a schedule")
                    searchHint("Search schedules")
                }
            }
            remainingFields()
            chooseServer(server)
            chooseWhenOff(whenOff)
            placement(using = PlacementSdkProvider)
        }
}
