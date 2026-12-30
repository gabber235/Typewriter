package com.typewritermc.stored

import com.typewritermc.formula.stableId
import com.typewritermc.formula.stableRandom
import com.typewritermc.identity.Thing
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.typed_value.PortableValue
import java.util.concurrent.CancellationException
import kotlin.random.Random
import kotlin.time.Instant

/** Facts for optimistic validation and the final values to install atomically. Null represents an absent row. */
data class EvaluatedWrite(
    val expected: Map<Place, Any?>,
    val changes: Map<Place, Any?>,
    val refusal: Refused?,
    /** What it ended. Each takes more rows with it than are among the [changes], which hold what is there after that. */
    val ended: List<Ending> = emptyList(),
    /** What each changed place had before, without what this write ended, so an emptied value was empty before too. */
    val previous: Map<Place, Any?> = expected.filterKeys(changes::containsKey),
    /** The places among the [changes] that were only emptied. */
    val emptied: Set<Place> = emptySet(),
    /** What it gives whoever made it, by name. */
    val kept: Map<String, PortableValue> = emptyMap(),
)

/** What one transaction leaves at [place], and what it found there. Null represents an absent row. */
data class StoredWrite(
    val place: Place,
    val previous: Any?,
    val value: Any?,
)

/** The rows a write starts from. */
fun interface SavedRows {
    /** What is saved at [place], or null without a row. */
    fun at(place: Place): Any?

    /** The rows [within] a place, only those [holding] a value when one is given. */
    fun within(
        within: Place,
        holding: DataValue?,
    ): Map<Place, Any?> = emptyMap()

    /** Where the row of [place] is kept, when that is not the place code names. */
    fun placeOf(place: Place): Place = place
}

/**
 * Evaluates ordered submissions on a private view. After the body of each, [accept] judges every place it wrote, together
 * and in the order it first wrote them, so a rule sees only what the whole write leaves, whichever way it was reached. No
 * extension code runs during database validation. A place that code names is kept where [saved] says it is.
 */
class WriteEvaluation(
    private val saved: SavedRows,
    private val run: WriteRun = WriteRun.first(),
    private val mentions: Mentions = Mentions.None,
    private val apply: ThingTransaction.(Changes) -> Unit = { require(false, "Changes field is unavailable") },
    private val accept: ThingTransaction.(List<StoredWrite>) -> Unit = {},
) {
    constructor(snapshot: Map<Place, Any?>, run: WriteRun = WriteRun.first()) : this(snapshot::get, run)

    /** Whole milliseconds, as a stored moment keeps, so Kotlin and formulas of one write see the same time. */
    private val now = Instant.fromEpochMilliseconds(run.now.toEpochMilli())
    private val proposed = mutableMapOf<Place, Any?>()
    private val ended = mutableListOf<Ending>()

    private fun current(place: Place): Any? = proposed.getOrElsePresent(place) { ended.leave(place, saved.at(place)) }

    /** What is left of [value] at [place] after all of these. */
    private fun List<Ending>.leave(
        place: Place,
        value: Any?,
    ): Any? =
        fold(value) { left, ending ->
            if (left == null || ending.takes(place)) null else mentions.without(ending.thing, place, left)
        }

    @Suppress("UNCHECKED_CAST")
    fun <T : Any> read(place: Settable<T>): T? = current(saved.placeOf(place.place)) as T?

    fun evaluate(write: Write): EvaluatedWrite = evaluate { with(write) { run() } }

    fun evaluate(write: GuardedWrite): EvaluatedWrite = evaluate { with(write) { run() } }

    // Any exception crossing the extension boundary aborts the complete write.
    @Suppress("TooGenericExceptionCaught")
    private fun evaluate(body: GuardedTransaction.() -> Unit): EvaluatedWrite {
        val transaction = Evaluation()
        try {
            transaction.body()
            if (transaction.refusal == null) transaction.accept(transaction.written())
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            transaction.refuse(failure.message ?: "Transaction failed")
        }
        val changes = if (transaction.refusal == null) transaction.changes.toMap() else emptyMap()
        if (transaction.refusal != null) return EvaluatedWrite(transaction.expected.toMap(), changes, transaction.refusal)
        proposed.entries.forEach { it.setValue(transaction.ended.leave(it.key, it.value)) }
        proposed.putAll(changes)
        ended += transaction.ended
        return EvaluatedWrite(
            transaction.expected.toMap(),
            changes,
            null,
            transaction.ended.toList(),
            changes.keys.associateWith(transaction::previous),
            transaction.emptied.toSet(),
            transaction.kept.toMap(),
        )
    }

    private inner class Evaluation :
        ThingTransaction,
        ChangeScope {
        override fun applyChanges(changes: Changes) = apply.invoke(this, changes)

        override val now: Instant get() = this@WriteEvaluation.now
        override val random: Random by lazy { stableRandom(run.id) }
        val expected = mutableMapOf<Place, Any?>()
        val changes = mutableMapOf<Place, Any?>()
        val ended = mutableListOf<Ending>()
        val emptied = mutableSetOf<Place>()
        val kept = linkedMapOf<String, PortableValue>()
        private val made = mutableMapOf<String, Int>()
        var refusal: Refused? = null
            private set

        fun written(): List<StoredWrite> = changes.map { (place, value) -> StoredWrite(place, previous(place), value) }

        fun previous(place: Place): Any? = ended.leave(place, expected.getValue(place))

        fun refuse(message: String) {
            if (refusal == null) refusal = Refused(message)
        }

        override fun require(
            condition: Boolean,
            message: String?,
        ) {
            if (!condition) {
                val reason = message ?: "Requirement failed"
                refuse(reason)
                throw IllegalStateException(reason)
            }
        }

        private fun expect(place: Place): Any? =
            expected.getOrElsePresent(place) {
                current(place).also { expected[place] = it }
            }

        @Suppress("UNCHECKED_CAST")
        override fun <T : Any> read(place: Settable<T>): T? =
            saved.placeOf(place.place).let { at -> changes.getOrElsePresent(at) { ended.leave(at, expect(at)) } } as T?

        override fun <T : Any> set(
            place: Settable<T>,
            value: T,
        ) {
            require(place.keysOf(value) == place.place.keys, "A stored record cannot change its owners")
            change(saved.placeOf(place.place), value)
        }

        override fun clear(place: Settable<*>) = change(saved.placeOf(place.place), null)

        private fun change(
            place: Place,
            value: Any?,
        ) {
            expect(place)
            changes[place] = value
            emptied -= place
        }

        override fun rows(
            within: Place,
            holding: DataValue?,
        ): Map<Place, Any> {
            val stored = saved.within(within, holding)
            val written = (proposed.keys + changes.keys).filter(within::covers)
            return buildMap {
                for (place in stored.keys + written) {
                    val found = proposed.getOrElsePresent(place) { this@WriteEvaluation.ended.leave(place, stored[place]) }
                    val left = changes.getOrElsePresent(place) { ended.leave(place, found) }
                    if (left != null) put(place, left)
                }
            }
        }

        override fun keep(
            name: String,
            value: PortableValue,
        ) {
            kept[name] = value
        }

        override fun nextId(origin: String): String {
            val count = made.merge(origin, 1, Int::plus)
            return stableId(run.id, origin, count.toString())
        }

        override fun end(
            thing: Thing<*>,
            row: Place,
        ) {
            expect(row)
            val ending = Ending(thing, row)
            changes.keys.removeIf(ending::takes)
            emptied.removeIf(ending::takes)
            changes.replaceAll { place, value -> listOf(ending).leave(place, value) }
            val others = mentions.of(thing).filterNot { ending.takes(it) || changes.containsKey(it) }
            // What an earlier line ended took these rows, or emptied them of that already.
            others.forEach { changes[it] = (ended + ending).leave(it, expect(it)) }
            emptied += others
            ended += ending
        }
    }
}

private inline fun Map<Place, Any?>.getOrElsePresent(
    key: Place,
    missing: () -> Any?,
): Any? = if (containsKey(key)) get(key) else missing()
