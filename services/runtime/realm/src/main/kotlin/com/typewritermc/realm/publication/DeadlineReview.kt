package com.typewritermc.realm.publication

import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.engine.CompiledArtifact
import com.typewritermc.events.CalendarSubscriberDefinition
import com.typewritermc.events.DeadlineSubscriberDefinition
import com.typewritermc.events.DeadlineSubscriberFields
import com.typewritermc.formula.books.BookCopies
import com.typewritermc.formula.books.isReusable
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.OwnerOf
import com.typewritermc.realm.checking.contentOfDeadline
import com.typewritermc.realm.storage.CalendarSubscription
import com.typewritermc.realm.storage.DeadlineSubscription
import com.typewritermc.realm.storage.StoredRepository
import com.typewritermc.types.Resource
import com.typewritermc.types.catalog.mapTypeUses
import com.typewritermc.types.field
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.transformLatest
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.compiled_content.PublishedContent
import skirout.editor.v1.diagnostic.Diagnostic
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Duration.Companion.seconds

/** What a release means for what waits for a moment, and the subscriptions it keeps. */
internal class DeadlineAssessment(
    val findings: List<Diagnostic>,
    val kept: Set<String>,
    /** Looks which events that go are waited for now, since a value can start to wait after the review. */
    val stillWaiting: suspend () -> List<Diagnostic>,
)

/**
 * Reviews what a release does to the events that wait for a moment a variable says. An event that is still waited for
 * cannot go or move to another variable, because its jobs would never finish. One that is new or says another moment, also
 * through a definition or a reference, looks at values that are already stored, and can run for them at once, so the
 * creator is told how many there are.
 *
 * An event on a schedule can always go. The release then waits for the moment that it is running.
 */
internal class DeadlineReview(
    private val stored: StoredRepository,
    private val published: PublishedExecution,
) {
    /** The jobs that blocked the last review, by their subscription. */
    private val blocking = MutableStateFlow(emptyMap<String, Int>())

    /** Emits when the jobs that blocked the last review changed. It looks at them only while there are any. */
    @OptIn(ExperimentalCoroutinesApi::class)
    val changes: Flow<Unit> =
        blocking.transformLatest { before ->
            while (before.isNotEmpty()) {
                delay(LOOK)
                if (waiting().filterKeys(before::containsKey) != before) emit(Unit)
            }
        }

    /** The jobs that have to be done before their event can go. A schedule has none. */
    private fun waiting() = stored.waiting(DeadlineSubscription.PREFIX)

    /** Starts no moment of an event outside [kept] while [release] runs, whether that goes through or not. */
    suspend fun <T> holding(
        kept: Set<String>,
        release: suspend () -> T,
    ): T = stored.holdSchedules(kept, release)

    /**
     * Waits until no event outside [kept] is running a moment, but no longer than [LIMIT], since one that always fails
     * would never be done.
     */
    suspend fun awaitMoments(kept: Set<String>) {
        withTimeoutOrNull(LIMIT) { stored.schedulesRest(kept).first { it } }
    }

    /**
     * Reviews [view], which was judged as [resources] and compiled to [compiled], against the [selected] publication. What
     * can no longer be read of that publication counts as changed.
     */
    suspend fun review(
        selected: PublishedContent?,
        view: AuthoringView,
        resources: Map<ResourceId, ResourceReadiness>,
        compiled: List<CompiledArtifact>,
    ): DeadlineAssessment {
        val candidates = Candidates(view, resources)
        val left = waiting().filterKeys { it !in candidates.kept }
        blocking.value = left
        val released = if (left.isEmpty() && candidates.subscriptions.isEmpty()) emptyMap() else released(selected, compiled)
        return DeadlineAssessment(candidates.stillWaiting(left, released) + candidates.moved(released), candidates.kept) {
            val now = waiting().filterKeys { it !in candidates.kept }
            if (now.isEmpty()) emptyList() else candidates.stillWaiting(now, released(selected, compiled))
        }
    }

    /** The resources of the selected publication as it released them, by their id. */
    private suspend fun released(
        selected: PublishedContent?,
        compiled: List<CompiledArtifact>,
    ): Map<ResourceId, DataValue.RecordWrapper> =
        selected
            ?.let { published.facts(it, compiled) }
            .orEmpty()
            .flatMap { it.resources }
            .mapNotNull { resource ->
                (resource.value.payload.unwrapNamed() as? DataValue.RecordWrapper)?.let { resource.key.source to it }
            }.toMap()

    private inner class Candidates(
        private val view: AuthoringView,
        private val resources: Map<ResourceId, ResourceReadiness>,
    ) {
        /** The copies that the uses in the saved content make, or null without any reusable book. A broken use makes none. */
        private val copies: BookCopies? =
            if (view.resources.values.none { it.isReusable }) {
                null
            } else {
                val ready = view.resources.filterKeys { resources[it] is ResourceReadiness.Ready }
                val owners = view.read { reads -> ready.keys.mapNotNull { id -> reads.read(OwnerOf(id))?.let { id to it } }.toMap() }
                BookCopies(ready, owners, view.catalog.checked)
            }

        private fun copiesOf(entry: ResourceId): List<ResourceIdentity<*>> =
            (copies?.pathsOf(entry) ?: setOf(emptyList())).map { ResourceIdentity<Resource>(entry.toResourceId(), InstancePath(it)) }

        /** The events of the saved content that wait for a variable, by their subscription. */
        val subscriptions: Map<String, DeadlineSubscription> =
            entriesOf(DeadlineSubscriberDefinition.id)
                .flatMap { (entry, record) ->
                    val variable = DataValue.RecordWrapper(record.payload).variable()
                    if (variable == null) emptyList() else copiesOf(entry).map { DeadlineSubscription(it, variable) }
                }.associateBy { it.encoded }

        /** What the saved content still waits for, by a variable or by a schedule. */
        val kept: Set<String> =
            subscriptions.keys +
                entriesOf(CalendarSubscriberDefinition.id).keys.flatMap(::copiesOf).map { CalendarSubscription(it).encoded }

        private fun entriesOf(type: TypeDefinitionId) =
            view.resources.filterValues { view.catalog.checked.isNominalSubtype(it.configuration.definition, type) }

        /** What is said about each event that goes while the jobs in [left] have to be done for it. */
        fun stillWaiting(
            left: Map<String, Int>,
            released: Map<ResourceId, DataValue.RecordWrapper>,
        ): List<Diagnostic> = left.map { (subscription, jobs) -> stillWaiting(DeadlineSubscription.decode(subscription), jobs, released) }

        private fun stillWaiting(
            subscription: DeadlineSubscription,
            jobs: Int,
            released: Map<ResourceId, DataValue.RecordWrapper>,
        ): Diagnostic {
            val entry = nameOf(subscription.entry.resource.toSkir(), released)
            val variable = nameOf(subscription.variable, released)
            val at =
                when {
                    subscription.entry.resource.toSkir() in view.resources -> {
                        ValueLocation(resource = subscription.entry.resource.toSkir(), path = DeadlineSubscriberFields.variable.path)
                    }

                    subscription.variable in view.resources -> {
                        ValueLocation.of(subscription.variable)
                    }

                    else -> {
                        null
                    }
                }
            val message =
                "`$entry` still has to run for ${values(jobs)} of `$variable`. " +
                    "Let them finish or cancel them before it goes or uses another variable."
            return publicationDiagnostic(STILL_WAITING, message, at)
        }

        /** What is said about each event that is new or says another moment than it did in [released]. */
        fun moved(released: Map<ResourceId, DataValue.RecordWrapper>): List<Diagnostic> =
            // Every use of a book has the same event, which is said once.
            subscriptions.values.distinctBy { it.entry.resource }.mapNotNull { subscription ->
                val entry = subscription.entry.resource.toSkir()
                if (resources[entry] !is ResourceReadiness.Ready || subscription.stays(released)) return@mapNotNull null
                val export = (resources[subscription.variable] as? ResourceReadiness.Ready)?.export as? CompiledExport.StoredWrapper
                val path = export?.value?.holds ?: return@mapNotNull null
                val variable = ValueLocation(resource = subscription.variable, path = path)
                val rows = stored.count(StoredDeclaration.serializer.toJsonCode(StoredDeclaration.ContentWrapper(variable)))
                if (rows == 0L) return@mapNotNull null
                val message =
                    "`${nameOf(entry, released)}` will look at ${values(rows.toInt())} of " +
                        "`${nameOf(subscription.variable, released)}`, and runs at once where its deadline has already passed."
                publicationDiagnostic(DEADLINE_MOVED, message, ValueLocation(resource = entry, path = DEADLINE_PATH))
                    .copy(severity = DiagnosticSeverity.WARNING)
            }

        /** Whether this event says the same moment for every value as in [released], because all that says it is the same. */
        private fun DeadlineSubscription.stays(released: Map<ResourceId, DataValue.RecordWrapper>): Boolean {
            val event = entry.resource.toSkir()
            return released[event]?.variable() == variable &&
                view.read { reads -> with(reads) { contentOfDeadline(event, view.resources) } }.all { place ->
                    val next = (resources[place.resource] as? ResourceReadiness.Ready)?.value?.value
                    // A release names every type in full.
                    next?.mapTypeUses(view.catalog.checked::expand)?.valueAt(place.path) == released[place.resource]?.valueAt(place.path)
                }
        }

        private fun nameOf(
            resource: ResourceId,
            released: Map<ResourceId, DataValue.RecordWrapper>,
        ): String {
            val record = view.resources[resource]?.let { DataValue.RecordWrapper(it.payload) } ?: released[resource]
            return (record?.field("name") as? DataValue.StringValueWrapper)?.value ?: resource.value
        }
    }

    private companion object {
        val LOOK = 1.seconds

        /** Well within the time that the panel waits for the answer of a publish. */
        val LIMIT = 5.seconds
        val DEADLINE_PATH = DeadlineSubscriberFields.deadline.path
        const val STILL_WAITING = "deadline_still_waiting"
        const val DEADLINE_MOVED = "deadline_moved"

        fun values(count: Int) = if (count == 1) "1 stored value" else "$count stored values"

        fun DataValue.RecordWrapper.variable(): ResourceId? =
            (field("variable")?.unwrapNamed() as? DataValue.LinkWrapper)?.value?.target?.resource
    }
}
