package com.typewritermc.realm.storage

import com.typewritermc.formula.execution.BrokenRequirement
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.Mention
import com.typewritermc.formula.execution.RowReader
import com.typewritermc.formula.execution.broken
import com.typewritermc.formula.execution.decodeRow
import com.typewritermc.formula.execution.mentions
import com.typewritermc.formula.execution.thingAt
import com.typewritermc.formula.execution.without
import com.typewritermc.stored.Place
import com.typewritermc.stored.Refused
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredWrite
import com.typewritermc.stored.WriteRun
import kotlinx.coroutines.delay
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.stored.WhenRefused
import skirout.editor.v1.type_catalog.DataValue
import java.util.concurrent.CancellationException
import java.util.concurrent.ConcurrentHashMap

// A reset gives everything of a player its default again, and the requirements judge that as they judge any change. When one
// refuses a part, that part has to keep its value, together with what that value cannot do without. Whoever asks for the reset
// chooses whether that blocks all of it or the rest is reset, in one change.

/** What a reset can be refused by, as it is stored. */
internal data class ResetScope(
    /** The player and everything that ends with them, such as their sessions. */
    val affected: Set<String>,
    /** The rows with requirements that are theirs or point to what goes. */
    val judged: Set<StoredAddress>,
    /** The rows of their things with an `Id`. Such a thing goes for good, where any other starts again with its defaults. */
    val things: Set<StoredAddress>,
)

/** What a reset was judged by: its [scope] among the declarations that can refuse it and those of things with an `Id`. */
internal class ResetJudges(
    val scope: ResetScope,
    val guarded: Set<String>,
    val made: Set<String>,
)

/** What a reset leaves as it was. */
internal class ResetRemains(
    /** The rows that stay, each with what the requirement that keeps it says. */
    val kept: Map<StoredAddress, String> = emptyMap(),
    /** What finds the rows that point to a thing that stays, and those rows. */
    val mentions: Set<String> = emptySet(),
    val pointing: Set<StoredAddress> = emptySet(),
)

/** A reset as it was judged, which is stored only while all of that still holds. */
internal class StoredReset(
    val judges: ResetJudges,
    val remains: ResetRemains,
    /** What it read, and every row that has to say again what it points to. */
    val evaluation: StoredEvaluation,
    /** Why nothing can be reset. */
    val refusal: String?,
)

internal sealed interface ResetOutcome {
    /** Everything was reset but the rows of [kept], each with what the requirement that keeps it says. */
    data class Done(
        val kept: Map<StoredAddress, String>,
    ) : ResetOutcome

    /** Nothing was changed, since the rows of [kept] would have to stay, each with what the requirement that keeps it says. */
    data class Blocked(
        val kept: Map<StoredAddress, String>,
    ) : ResetOutcome

    /** Nothing was changed, and no part can be, because of what [message] says. */
    data class Impossible(
        val message: String,
    ) : ResetOutcome

    /** The player began again or was deleted since. */
    data object Stale : ResetOutcome
}

/** Gives what is published where a view of the store reads, and how values are stored there. */
internal typealias PublishedReader = suspend StoredView.((StoredCodec, ExecutionValues?) -> Unit) -> Unit

/** Resets [owner] while they have [lifetime], by the requirements that are [published], and does as [refused] says when one refuses. */
internal suspend fun StoredRepository.reset(
    owner: String,
    lifetime: String,
    refused: WhenRefused,
    run: WriteRun,
    published: PublishedReader,
): ResetOutcome {
    while (lifetime(owner) == lifetime) {
        val view = view(publication(), emptyMap())
        var judged: StoredReset? = null
        view.published { codec, execution -> judged = judge(owner, view, codec, execution, run) }
        val reset = judged ?: return ResetOutcome.Stale
        if (reset.evaluation.pending.isEmpty()) {
            val outcome = reset.outcome(refused)
            val holds = if (outcome is ResetOutcome.Done) commit(owner, lifetime, reset) else holds(owner, lifetime, reset)
            if (holds) return outcome
        }
        // Something it read changed or is still being computed, so it is judged again.
        delay(1)
    }
    return ResetOutcome.Stale
}

private fun StoredReset.outcome(refused: WhenRefused): ResetOutcome =
    when {
        refusal != null -> ResetOutcome.Impossible(refusal)
        remains.kept.isNotEmpty() && refused != WhenRefused.KEEP -> ResetOutcome.Blocked(remains.kept)
        else -> ResetOutcome.Done(remains.kept)
    }

/** What a reset of [owner] leaves as [view] reads the store, or null when they are gone. */
private fun StoredRepository.judge(
    owner: String,
    view: StoredView,
    codec: StoredCodec,
    execution: ExecutionValues?,
    run: WriteRun,
): StoredReset? {
    val guarded = execution?.run { guarded.mapTo(linkedSetOf(), ::declarationOf) }.orEmpty()
    val made = execution?.run { made.mapTo(linkedSetOf(), ::declarationOf) }.orEmpty()
    val scope = resetScope(owner, guarded, made) ?: return null
    val judges = ResetJudges(scope, guarded, made)
    if (scope.judged.isEmpty() || execution == null) {
        return StoredReset(judges, ResetRemains(), view.result(), refusal = null)
    }
    val judged = JudgedReset(this, view, codec, execution, run, scope)
    // What cannot be judged cannot be reset, unless it only waits for a value that is still being computed.
    val refusal =
        try {
            judged.settle()
        } catch (failure: IllegalStateException) {
            if (failure is CancellationException) throw failure
            failure.message ?: "The requirements cannot be checked"
        }
    val staying = judged.staying
    val pointing = pointing(staying)
    if (refusal == null) judged.store(pointing)
    return StoredReset(judges, ResetRemains(judged.kept, staying, pointing), view.result(), refusal)
}

/** Finds out what has to stay when everything [scope] says goes. */
private class JudgedReset(
    private val repository: StoredRepository,
    private val view: StoredView,
    private val codec: StoredCodec,
    private val execution: ExecutionValues,
    private val run: WriteRun,
    private val scope: ResetScope,
) {
    private val ends = scope.affected.flatMapTo(hashSetOf(), ::mentionsOf)
    private val things =
        scope.things
            .mapNotNull { row ->
                readable("A key of ${row.declaration}") { codec.thingAt(codec.place(row.wire())).ownerKey() to row }
            }.toMap()

    /** The rows that stay as they are, each with what the requirement that keeps it says. */
    val kept = linkedMapOf<StoredAddress, String>()

    /** What finds a mention of a thing that stays, or of something that rests on it. */
    val staying: Set<String> get() = things.filterValues(kept::containsKey).keys.flatMapTo(linkedSetOf(), ::mentionsOf)

    /**
     * Keeps every row a requirement refuses to reset, until all of them hold for what is left. A requirement that did not
     * hold before keeps nothing. Gives why nothing can be reset when that ends nowhere.
     */
    fun settle(): String? {
        val now = codec.broken(execution, run, view.directRows, scope.judged.mapNotNull(::unchanged))
        val before = now.mapTo(hashSetOf()) { it.place to it.rule }

        fun broken(
            left: Left,
            rows: Collection<StoredAddress>,
        ): List<BrokenRequirement> =
            codec
                .broken(
                    execution,
                    run,
                    left,
                    rows.filter(left::isJudged).mapNotNull { address ->
                        write(address, { left.emptied(address, it) }, { left.of(address, it) })
                    },
                ).filter { (it.place to it.rule) !in before }

        while (true) {
            val broken = broken(Left(), scope.judged)
            if (broken.isEmpty()) return null
            val refused = broken.filter { it.place.address() !in kept }
            refused.forEach { keep(it.place.address(), it.says) }
            // What is kept as it was can only fail over something else it reads, which then has to stay too.
            for (failed in if (refused.isEmpty()) broken else emptyList()) {
                val left = Left()
                if (broken(left, listOf(failed.place.address())).isEmpty()) continue
                val lost = repository.unmaintained(left.lost)
                if (lost.isEmpty()) return failed.says
                lost.forEach { keep(it, failed.says) }
            }
        }
    }

    /** Keeps the row at [address] because of what a requirement [says], and each thing it could not be there without. */
    private fun keep(
        address: StoredAddress,
        says: String,
    ) {
        if (address in kept) return
        kept[address] = says
        val row = stored(address) ?: return
        val needed = address.within + mentions(address, row).orEmpty().flatMap { it.foundBy }
        things.filterKeys { thing -> mentionsOf(thing).any(needed::contains) }.values.forEach { keep(it, says) }
    }

    private fun stored(address: StoredAddress): DataValue? = view.stored(address)?.let(DataValue.serializer::fromJson)

    /** What the [row] at [address] points to, or null when nothing can read it any more, which stops no reset. */
    private fun mentions(
        address: StoredAddress,
        row: DataValue,
    ): List<Mention>? = readable("What ${address.declaration} points to") { codec.mentions(execution, codec.place(address.wire()), row) }

    /** A write of the row at [address] that leaves it as it is. */
    private fun unchanged(address: StoredAddress): StoredWrite? = write(address, { it }, { it })

    /** A write of the row at [address], which had [previous] and leaves [next], or null when it cannot be read any more. */
    private fun write(
        address: StoredAddress,
        previous: (DataValue) -> DataValue?,
        next: (DataValue) -> DataValue?,
    ): StoredWrite? {
        val row = stored(address) ?: return null
        return readable("What is reset at ${address.declaration}") {
            val place = codec.place(address.wire())
            val (before, after) = listOf(previous(row), next(row)).map { left -> left?.let { codec.judgedRow(execution, place, it) } }
            StoredWrite(place, before, after)
        }
    }

    /**
     * Stores what stays, with every one of [pointing], the rows that point to a thing that stays. The cleanup empties the ones
     * that nothing can read.
     */
    fun store(pointing: Set<StoredAddress>) {
        val left = Left()
        val others = pointing.filter { !left.isReset(it) && stored(it)?.let { row -> mentions(it, row) } != null }
        val rows =
            (kept.keys + others).associateWith { address ->
                stored(address)?.let { left.of(address, it) }?.let(DataValue.serializer::toJson)
            }
        view.leave(codec, rows, run, execution)
    }

    private fun Place.address() = codec.wire(this).address()

    /** What is stored as a reset leaves it that keeps what is [kept] by now. */
    private inner class Left : RowReader {
        private val going = things.filterValues { it !in kept }
        private val gone = going.keys.flatMapTo(hashSetOf(), ::mentionsOf)
        private val stays = staying

        /** The rows whose reset showed in what was read. */
        val lost: MutableSet<StoredAddress> = ConcurrentHashMap.newKeySet()

        override fun row(place: StoredPlace): DataValue? = view.directRows.row(place)?.let { read(place, it) }

        // What the rows hold is not asked for, since one that is reset holds something else.
        override fun rows(query: StoredPlace): Map<StoredPlace, DataValue> =
            buildMap {
                view.directRows.rows(query.copy(holding = null)).forEach { (place, row) -> read(place, row)?.let { put(place, it) } }
            }

        private fun read(
            place: StoredPlace,
            row: DataValue,
        ): DataValue? = of(place.address(), row).also { if (it != row) lost += place.address() }

        /** What is left of the [row] at [address], or null when it goes or has its defaults again. */
        fun of(
            address: StoredAddress,
            row: DataValue,
        ): DataValue? = if (isReset(address)) null else emptied(address, row)

        /** The [row] at [address] without what it points to that goes, which it is told it had before too. */
        fun emptied(
            address: StoredAddress,
            row: DataValue,
        ): DataValue? = if (address in kept) row else row.without(mentions(address, row).orEmpty().filter(::goes), ends)

        /** Whether the row at [address] is one of the player's own and does not stay. */
        fun isReset(address: StoredAddress): Boolean = address !in kept && address.owners.any(scope.affected::contains)

        /** A row that goes with a thing is not judged, as when that thing is dropped. */
        fun isJudged(address: StoredAddress): Boolean =
            address in kept || (address !in going.values && address.within.none(going::containsKey))

        private fun goes(mention: Mention): Boolean {
            val stays = mention.foundBy.any(stays::contains) && mention.foundBy.none { it in gone || it in scope.affected }
            return !stays && mention.foundBy.any(ends::contains)
        }
    }
}
