package com.typewritermc.realm.storage

import com.typewritermc.events.RunsWhen
import com.typewritermc.formula.eval.FailedEvaluation
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.ReadRow
import com.typewritermc.formula.execution.decodeRow
import com.typewritermc.formula.execution.encodeRow
import com.typewritermc.formula.execution.ledger
import com.typewritermc.formula.execution.mentions
import com.typewritermc.formula.execution.toldPlace
import com.typewritermc.identity.Engine
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Due
import com.typewritermc.stored.EvaluatedWrite
import com.typewritermc.stored.OverrideInForce
import com.typewritermc.stored.Place
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.ToldOverrides
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.Ref
import com.typewritermc.types.toSkir
import kotlinx.serialization.json.JsonElement
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId
import java.time.Instant
import java.util.concurrent.CancellationException
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.toJavaInstant
import kotlin.time.toKotlinInstant

/**
 * A typed transaction sees only this attempt's observations. Validation still happens in the repository. Only [reporter],
 * the engine proven to have sent [call], may change what is reported for it.
 */
internal fun StoredView.execute(
    codec: StoredCodec,
    call: DataValue,
    run: WriteRun,
    execution: ExecutionValues? = null,
    occurrence: Boolean = false,
    reporter: Engine? = null,
) {
    val guarded = execution?.run { guarded.mapTo(linkedSetOf(), ::declarationOf) }.orEmpty()
    val evaluation =
        codec.ledger(execution, run, directRows) { thing ->
            // What nothing can read any more is left to the cleanup, so that it never refuses the end of what it points to.
            mentioning(thing.ownerKey(), guarded).map { it.wire() }.filter { canRead(codec, execution, it) }
        }
    val result = answered { codec.evaluate(call, evaluation) } ?: return
    result.refusal?.let { require(false, it.message) }
    requireReporter(result, reporter)
    kept = result.kept
    emptied = result.emptied.mapTo(hashSetOf()) { codec.wire(it).address() }
    val seen = execution?.withStoredRows(run.now.toKotlinInstant(), stored = fieldRows)
    val changes = RowChanges(result.expected, result.previous, result.changes)
    val subscribed = execution?.let { SubscribedChanges(this, codec, it, run, changes) }
    result.changes.forEach { (place, value) ->
        store(codec, seen, place, value, anyone = occurrence || place in result.emptied)
    }
    if (result.ended.isNotEmpty()) end(codec, execution, result, guarded)
    subscribed?.bind()
}

/** Whether there is a [row] and it can be read. One that was found is gone by now when its owner was deleted since. */
private fun StoredView.canRead(
    codec: StoredCodec,
    execution: ExecutionValues?,
    row: StoredPlace,
): Boolean =
    readable("What is stored at ${row.declaration}") {
        directRows.row(row)?.let {
            codec.judgedRow(execution, codec.place(row), it)
            true
        }
    } == true

/** The [row] at [place] for a requirement, which cannot judge one from before a key of its variable changed. */
internal fun StoredCodec.judgedRow(
    execution: ExecutionValues?,
    place: Place,
    row: DataValue,
): Any? {
    check(execution?.hasPresentKeys(place) != false) { "This was made before its variable had its present keys" }
    return decodeRow(execution, place, row)
}

/** Stores [value] at [place], which belongs to someone the call names unless it may be [anyone]. */
private fun StoredView.store(
    codec: StoredCodec,
    execution: ExecutionValues?,
    place: Place,
    value: Any?,
    anyone: Boolean,
) {
    val row = value?.let { codec.encodeRow(execution, place, it) }
    val address = codec.wire(place).address()
    // Whoever ends something never has to know everyone who points to it.
    if (anyone) requireExistingOwners(address) else requireSubmittedOwners(address)
    set(address, row?.let(DataValue.serializer::toJson), row?.let { codec.mentions(execution, place, it) }.orEmpty())
    armDue(codec, place, value)
    execution?.let { armEvents(codec, it, place, value) }
}

/** Keeps the [result] of the rule [key], which belongs at [place]. */
internal fun StoredView.produce(
    key: String,
    address: StoredAddress,
    result: Stored,
    codec: StoredCodec,
    place: Place,
) {
    val row = codec.encode(result)
    produce(key, address, DataValue.serializer.toJson(row), codec.mentions(null, place, row))
}

private fun StoredView.end(
    codec: StoredCodec,
    execution: ExecutionValues?,
    result: EvaluatedWrite,
    guarded: Set<String>,
) {
    for ((thing, row) in result.ended) end(codec.encode(thing).ownerKey(), codec.wire(row).address(), guarded)
    for ((place, value) in result.previous) {
        previous(codec.wire(place).address(), value?.let { DataValue.serializer.toJson(codec.encodeRow(execution, place, it)) })
    }
}

/**
 * Stores each of [addresses] as it reads now that something it pointed to ended, for the events that follow it and the
 * moments it says too. Nothing can refuse this, since the change that ended it is done.
 */
internal fun StoredView.empty(
    codec: StoredCodec,
    addresses: Set<StoredAddress>,
    run: WriteRun,
    execution: ExecutionValues?,
) {
    leave(codec, addresses.associateWith(::stored), run, execution)
}

/**
 * Stores each of [rows] with what it says is left there, for the events that follow it and the moments it says too, to whom
 * what went was gone before.
 */
internal fun StoredView.leave(
    codec: StoredCodec,
    rows: Map<StoredAddress, JsonElement?>,
    run: WriteRun,
    execution: ExecutionValues?,
) {
    val places =
        rows.keys.mapNotNull { address -> readable("A key of ${address.declaration}") { address to codec.place(address.wire()) } }.toMap()

    fun read(rows: Map<StoredAddress, JsonElement?>): Map<Place, Any?> =
        places.entries.associate { (address, place) ->
            val read = "What is left at ${place.declaration}"
            place to rows[address]?.let { readable(read) { codec.decodeRow(execution, place, DataValue.serializer.fromJson(it)) } }
        }
    val left = read(rows)
    val found = read(rows.mapValues { (address, _) -> stored(address) })
    val seen = execution?.withStoredRows(run.now.toKotlinInstant(), stored = fieldRows)
    val subscribed = execution?.let { SubscribedChanges(this, codec, it, run, RowChanges(found, left, left)) }
    for ((address, row) in rows) {
        val place = places[address]
        val mentions =
            row?.takeIf { place != null }?.let {
                val read = "What ${address.declaration} points to"
                readable(read) { codec.mentions(execution, checkNotNull(place), DataValue.serializer.fromJson(it)) }
            }
        set(address, row, mentions.orEmpty())
        previous(address, row)
        if (place == null) continue
        val moments =
            seen?.let {
                readable(
                    "The moments of ${place.declaration}",
                ) { it.moments(place, ReadRow(left[place], it.toldAt(place))) }
            }
        moments?.let { arm(address, it) }
    }
    subscribed?.bind()
}

private fun StoredView.requireReporter(
    result: EvaluatedWrite,
    reporter: Engine?,
) {
    for ((place, value) in result.changes) {
        val report = value as? ServerReport ?: result.expected[place] as? ServerReport ?: continue
        require(report.engine == reporter, FOREIGN_REPORT)
    }
}

internal const val FOREIGN_REPORT = "Only the server itself can report what it has"

/** The realm ends a [value] with a time when that time passes. Without a value, nothing at [place] waits any longer. */
private fun StoredView.armDue(
    codec: StoredCodec,
    place: Place,
    value: Any?,
) {
    if (!codec.isDue(place.declaration)) return
    val address = codec.wire(place).address()
    arm(address, mapOf(address.dueSubscription to (value as Due?)?.at?.toJavaInstant()))
}

/**
 * Every event that waits for a moment a variable says waits for what that reads as, now that [place] holds [value], which is
 * its row or what is told about it. One it cannot read refuses the write.
 */
private fun StoredView.armEvents(
    codec: StoredCodec,
    execution: ExecutionValues,
    place: Place,
    value: Any?,
) {
    val variable = execution.rowOfVariable(place)?.takeIf(execution::isWaitedFor) ?: return
    answered {
        val row =
            if (variable == place) {
                ReadRow(value, execution.toldAt(place))
            } else {
                ReadRow(saved(codec, execution, variable), (value as ToldOverrides?)?.takeIf { it.by.isNotEmpty() })
            }
        execution.moments(variable, row)
    }?.let { arm(codec.wire(variable).address(), it) }
}

/** What is saved in the row at [place] by now, or null without one. */
private fun StoredView.saved(
    codec: StoredCodec,
    execution: ExecutionValues,
    place: Place,
): Any? = directRows.row(codec.wire(place))?.let { codec.decodeRow(execution, place, it) }

private fun ExecutionValues.isWaitedFor(place: Place): Boolean = (place.declaration as Declaration.Content).resource.toSkir() in waiting

/** What every event that waits for a moment the variable at [place] says waits for now it reads as [row], or null without one. */
private fun ExecutionValues.moments(
    place: Place,
    row: ReadRow,
): Map<String, Instant?>? {
    if (place.declaration !is Declaration.Content) return null
    return waitingFor(place).ifEmpty { null }?.associate { it.encoded to it.moment(this, row) }
}

/**
 * The changes of variables that entries follow, from [changes].found to what they hold next, by their own rows and by what is
 * told about those. Whoever follows one is told what it had before without everything that ended. Create it before the
 * changes are set, and [bind] it after.
 */
private class SubscribedChanges(
    private val view: StoredView,
    private val codec: StoredCodec,
    private val execution: ExecutionValues,
    private val run: WriteRun,
    private val changes: RowChanges,
) {
    private val followed =
        rowsNow().let { rows ->
            changes.next.keys
                .mapNotNullTo(linkedSetOf(), execution::rowOfVariable)
                .filter { execution.isFollowed(it) }
                .map { FollowedRow(it, rows) }
        }

    fun bind() = rowsNow().let { rows -> followed.forEach { it.bind(rows) } }

    /** The rows as they are changed so far. What this reads is remembered, so a later change needs another. */
    private fun rowsNow() = execution.withStoredRows(run.now.toKotlinInstant(), stored = view.fieldRows)

    /** A [row] with every default, which is [added] apart when the stored one does not keep all of those itself. */
    private class Filled(
        val row: Any?,
        val added: JsonElement?,
    )

    /** The row of a variable at [place], which this changes itself, or by what is told about it. */
    private inner class FollowedRow(
        private val place: Place,
        rows: ExecutionValues,
    ) {
        private val variable = (place.declaration as Declaration.Content).resource.toSkir()
        private val address = codec.wire(place).address()
        private val toldPlace = toldPlace(place)
        private val isSaved = place in changes.next
        private val isTold = toldPlace != null && toldPlace in changes.next
        private val savedBefore = if (isSaved) changes.previous[place] else view.saved(codec, execution, place)

        // A server that comes back changes only what differs from what it told before, so that counts here also while it was off.
        private val toldBefore = if (isTold) told(changes.previous) else rows.toldAt(place)
        private val before = filled(savedBefore, rows)

        /** What a save replaced, which holds more than [before] when something it pointed to ended with this change. */
        private val found = if (isSaved && changes.found[place] != savedBefore) filled(changes.found[place], rows) else before

        private fun told(rows: Map<Place, Any?>) = toldPlace?.let(rows::get) as ToldOverrides?

        fun bind(rows: ExecutionValues) {
            val savedAfter = if (isSaved) changes.next[place] else savedBefore
            val toldAfter = if (isTold) told(changes.next) else toldBefore
            val after = filled(savedAfter, rows)
            val followers =
                execution.followers(place).map { (entry, fields) ->
                    Triple(entry, execution.runsWhen(entry.resource.toSkir()), fields)
                }
            val started = followers.filter { (entry, runsWhen, fields) -> starts(entry, runsWhen, fields, savedAfter, after, toldAfter) }
            val waiting = followers.mapNotNull { (entry, runsWhen, fields) -> waits(entry, runsWhen, fields) }
            view.subscribe(
                address,
                StoredFollowing(
                    rows = setOfNotNull(address, toldPlace?.let { codec.wire(it).address() }),
                    started = started.map { (entry) -> entry },
                    waiting = waiting,
                    before = rows(savedBefore, before, toldBefore),
                    after = rows(savedAfter, after, toldAfter),
                ),
            )
        }

        /** Whether this change starts the event [entry], which runs when [runsWhen] says and follows [fields], or all without them. */
        private fun starts(
            entry: ResourceIdentity<*>,
            runsWhen: RunsWhen,
            fields: Set<String>?,
            savedAfter: Any?,
            after: Filled?,
            toldAfter: ToldOverrides?,
        ): Boolean =
            with(execution) {
                when (runsWhen) {
                    RunsWhen.Saved -> isSaved && (fields == null || differs(found, null, after, null, fields) != false)
                    RunsWhen.ReadsDifferently -> made(savedAfter) || differs(found, toldBefore, after, toldAfter, fields) != false
                    is RunsWhen.OverrideBegins -> !toldBefore.has(runsWhen.override, entry) && toldAfter.has(runsWhen.override, entry)
                    is RunsWhen.OverrideEnds -> toldBefore.has(runsWhen.override, entry) && !toldAfter.has(runsWhen.override, entry)
                }
            }

        /** What the next save has to know of the event [entry], or null for one that no save starts. */
        private fun waits(
            entry: ResourceIdentity<*>,
            runsWhen: RunsWhen,
            fields: Set<String>?,
        ): StoredFollower? =
            when (runsWhen) {
                RunsWhen.Saved -> StoredFollower(entry, fields)
                RunsWhen.ReadsDifferently -> StoredFollower(entry, fields, toldBefore?.values?.keys.orEmpty())
                is RunsWhen.OverrideBegins, is RunsWhen.OverrideEnds -> null
            }

        /** Whether it exists only because of this change or no longer does. A thing that is made is new, whatever it reads as. */
        private fun made(savedAfter: Any?): Boolean = variable in execution.made && (savedBefore == null) != (savedAfter == null)

        /**
         * Whether one of [fields], or any without them, reads differently. Null is not known, when a default cannot be read. The
         * event then starts and is refused with why.
         */
        private fun differs(
            before: Filled?,
            toldBefore: ToldOverrides?,
            after: Filled?,
            toldAfter: ToldOverrides?,
            fields: Set<String>?,
        ): Boolean? {
            if (before == null || after == null) return null
            val changed =
                readable("What ${place.declaration} reads as, for the events that follow it,") {
                    execution.changedFields(variable, ReadRow(before.row, toldBefore), ReadRow(after.row, toldAfter))
                } ?: return null
            return if (fields == null) changed.isNotEmpty() else fields.any(changed::contains)
        }

        /** What a follower has to know of this row beside what the change holds. */
        private fun rows(
            saved: Any?,
            filled: Filled?,
            told: ToldOverrides?,
        ): Map<StoredAddress, JsonElement?> =
            buildMap {
                filled?.added?.let { put(address, it) }
                // A change that is only told does not hold the row itself.
                if (!isSaved && address !in this && filled != null && saved != null) put(address, encoded(saved))
                if (told != null) put(codec.wire(checkNotNull(toldPlace)).address(), DataValue.serializer.toJson(codec.encode(told)))
            }

        private fun encoded(row: Any): JsonElement = DataValue.serializer.toJson(codec.encodeRow(execution, place, row))

        /**
         * The [row] with the default of everything it does not keep, as the write has changed the rows so far, or null when one
         * cannot be read. The write stands without that default, and the events that need it are refused later.
         */
        private fun filled(
            row: Any?,
            rows: ExecutionValues,
        ): Filled? =
            readable("The default of ${place.declaration}, for the events that follow it,") {
                val filled = rows.filled(place, row)
                val added =
                    when (filled) {
                        // An empty default is one too, unlike one that cannot be read.
                        null -> DataValue.serializer.toJson(DataValue.NULL)

                        row -> null

                        else -> encoded(filled)
                    }
                Filled(filled, added)
            }
    }
}

private fun ExecutionValues.isFollowed(place: Place): Boolean = (place.declaration as Declaration.Content).resource.toSkir() in subscribers

/** Whether the override that the event [of] means by [chosen] is in force in what was told here, or any without one. */
context(execution: ExecutionValues)
private fun ToldOverrides?.has(
    chosen: Ref<*, *>?,
    of: ResourceIdentity<*>,
): Boolean =
    this != null &&
        values.values.any { told ->
            told.overrides.any { chosen == null || (it.override == chosen.target && execution.means(of, it)) }
        }

/** Whether the event [of] is about this copy of an override. One in the same book as the event is that of its own use. */
private fun ExecutionValues.means(
    of: ResourceIdentity<*>,
    told: OverrideInForce,
): Boolean = copies?.follows(of.resource.toSkir(), of.path.segments, told.override.toSkir(), told.path.segments) ?: true

/** What rows held as they were [found], which is their [previous] value once what ended is taken out of it, and hold [next]. */
private class RowChanges(
    val found: Map<Place, Any?>,
    val previous: Map<Place, Any?>,
    val next: Map<Place, Any?>,
)

/** What [read] gives, or null when it cannot be read, with the cause kept in the log because nothing is refused for it. */
internal fun <T : Any> readable(
    what: String,
    read: () -> T?,
): T? = readOr(read) { failure -> unreadable(what, failure) }

/**
 * What [read] gives, or [otherwise] when what is stored or published has no answer: a value that does not fit, or a formula
 * that failed. An answer that is only not there yet stops whoever asks, as a cancellation does.
 */
internal inline fun <T> readOr(
    read: () -> T,
    otherwise: (RuntimeException) -> T,
): T =
    try {
        read()
    } catch (failure: IllegalArgumentException) {
        otherwise(failure)
    } catch (failure: FailedEvaluation) {
        otherwise(failure)
    } catch (failure: IllegalStateException) {
        if (failure is CancellationException) throw failure
        otherwise(failure)
    }

private fun unreadable(
    what: String,
    failure: RuntimeException,
): Nothing? {
    log.log(Level.WARNING, "$what cannot be read", failure)
    return null
}

private val log: Logger = Logger.getLogger("com.typewritermc.realm.storage.StoredExecution")
