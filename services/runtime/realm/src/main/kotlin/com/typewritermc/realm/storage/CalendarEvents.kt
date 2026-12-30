package com.typewritermc.realm.storage

import com.typewritermc.authoring.root
import com.typewritermc.discovery.runExtension
import com.typewritermc.events.CalendarSubscriberFields
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.PublishedSchedule
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Place
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import kotlinx.serialization.json.Json
import skirout.editor.v1.type_catalog.ValuePath
import java.time.Clock
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.concurrent.ConcurrentHashMap
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.toJavaInstant
import kotlin.time.toKotlinInstant

/** How the event [entry] follows its schedule. */
internal data class CalendarSubscription(
    val entry: ResourceIdentity<*>,
) {
    val encoded: String get() = PREFIX + entry.json()

    companion object {
        const val PREFIX = "calendar-event:"

        fun decode(encoded: String) = CalendarSubscription(Json.parseToJsonElement(encoded.removePrefix(PREFIX)).copy())
    }
}

/**
 * Runs the entries that follow a schedule, once for each moment of it and never two moments of one entry together. The
 * next moment is stored, so it does not depend on when the realm runs. One that passed late or while an earlier one was
 * running makes way for the last that passed, and the schedule goes on from there.
 */
@Suppress("LongParameterList")
internal class CalendarEvents(
    private val repository: StoredRepository,
    private val codec: StoredCodec,
    private val catalog: RealmCatalogLease,
    private val clock: Clock,
    private val load: suspend (String, RealmCatalogLease) -> ExecutionValues,
) : StoredWorkPolicy {
    /** The schedules that failed, each with the publication that has it. They stand still until the next one or a restart. */
    private val stopped = ConcurrentHashMap.newKeySet<Pair<String, CalendarSubscription>>()

    override fun accepts(key: String) = key.startsWith(CalendarSubscription.PREFIX)

    override suspend fun changed(event: StoredInvalidation): List<StoredDependent> = emptyList()

    override suspend fun start(
        publication: String,
        now: Instant,
    ): Boolean {
        val calendars = load(publication, catalog).calendars.mapKeys { (entry, _) -> CalendarSubscription(entry) }
        if (calendars.isEmpty()) return false
        val since = repository.publishedAt(publication) ?: return false
        val held = repository.slots(calendars.keys.mapTo(linkedSetOf()) { it.encoded })
        return calendars.filterKeys { publication to it !in stopped }.count { (subscription, schedule) ->
            val waiting = held[subscription.encoded]
            val step = step(publication, subscription) { schedule.value.step(subscription, waiting, since, now) }
            step != null && repository.advance(publication, waiting, step.next, step.passed)
        } > 0
    }

    /** One extension's schedule that fails must not hold up the others, or anything else the realm keeps up to date. */
    private fun step(
        publication: String,
        subscription: CalendarSubscription,
        find: () -> Step?,
    ): Step? =
        runExtension(find) { failure ->
            stopped += publication to subscription
            log.log(
                Level.SEVERE,
                "The schedule of ${subscription.entry.resource.value} failed, so it stands still until the next publication",
                failure,
            )
            null
        }

    /** What a schedule waits for from now on, and the moment that [passed] and has to run for that. */
    private class Step(
        val next: StoredSlot,
        val passed: Instant? = null,
    )

    /**
     * How this schedule goes on from what it [held], or null while that is still to come. One that says something else than
     * when it was held, or that nothing was held for, starts at the first moment after its publication, [since].
     */
    private fun PublishedSchedule.step(
        subscription: CalendarSubscription,
        held: StoredSlot?,
        since: Instant,
        now: Instant,
    ): Step? {
        if (held?.schedule != written) return Step(after(since, subscription))
        val due = held.deadline.at
        if (due > now) return null
        val last = recurrence.latest(due.toKotlinInstant(), now.toKotlinInstant()).stored()
        check(last in due..now) { "It gave $last as the last moment from $due to $now" }
        return Step(after(last, subscription), passed = last)
    }

    private fun PublishedSchedule.after(
        moment: Instant,
        subscription: CalendarSubscription,
    ): StoredSlot {
        val next = recurrence.next(moment.toKotlinInstant()).stored()
        check(next > moment) { "It gave $next as the next moment after $moment" }
        return StoredSlot(StoredDeadline(subscription.encoded, subscription.address(), arm = 0, at = next), written)
    }

    /** Where the schedule is written, since no row waits for it. */
    private fun CalendarSubscription.address(): StoredAddress {
        val declaration = Declaration.Content(entry.resource, CalendarSubscriberFields.schedule.path)
        return codec.wire(Place(declaration, emptyMap(), ValuePath.root)).address()
    }

    override suspend fun evaluate(
        work: StoredWork,
        view: StoredView,
    ) {
        val moment = checkNotNull(work.deadline) { "A schedule only runs for a moment" }
        val entry = CalendarSubscription.decode(moment.subscription).entry
        val published = load(view.publication, catalog)
        if (entry !in published.calendars) return
        val now = maxOf(clock.instant(), moment.at)
        val run = WriteRun(work.key, now)
        view.followed(entry, given = null, run, published)
        val inputs = mapOf("scheduled" to moment.at.toKotlinInstant())
        val changes =
            view.answered {
                val execution = published.seenBy(view, now.toKotlinInstant())
                execution.field(entry, CalendarSubscriberFields.changes.path, inputs) as? Changes ?: Changes.NONE
            } ?: return
        view.make(changes, run, published)
    }

    private companion object {
        val log: Logger = Logger.getLogger(CalendarEvents::class.java.name)

        /** A moment as the realm stores it. */
        fun kotlin.time.Instant.stored(): Instant = toJavaInstant().truncatedTo(ChronoUnit.MILLIS)
    }
}
