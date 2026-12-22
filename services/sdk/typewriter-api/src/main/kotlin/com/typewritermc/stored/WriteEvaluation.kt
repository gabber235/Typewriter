package com.typewritermc.stored

import com.typewritermc.formula.stableRandom
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.concurrent.CancellationException
import kotlin.random.Random

/** Facts for optimistic validation and the final values to install atomically. Null represents an absent row. */
data class EvaluatedWrite(
    val expected: Map<Place, Any?>,
    val changes: Map<Place, Any?>,
    val refusal: Refused?,
)

/** What one transaction leaves at [place], and what it found there. Null represents an absent row. */
data class StoredWrite(
    val place: Place,
    val previous: Any?,
    val value: Any?,
)

/**
 * Evaluates ordered submissions on a private view. After the body of each, [accept] judges every place it wrote, once
 * and in the order it first wrote them, so a rule sees only the final value whichever way it was reached. No extension
 * code runs during database validation.
 */
class WriteEvaluation(
    private val load: (Place) -> Any?,
    private val run: WriteRun = WriteRun.first(),
    private val apply: GuardedTransaction.(Changes) -> Unit = { require(false, "Changes field is unavailable") },
    private val accept: GuardedTransaction.(StoredWrite) -> Unit = {},
) {
    constructor(snapshot: Map<Place, Any?>, run: WriteRun = WriteRun.first()) : this(snapshot::get, run)

    /** Whole milliseconds, as a stored moment keeps, so Kotlin and formulas of one write see the same time. */
    private val now = run.now.truncatedTo(ChronoUnit.MILLIS)
    private val proposed = mutableMapOf<Place, Any?>()

    private fun current(place: Place): Any? = proposed.getOrElsePresent(place) { load(place) }

    @Suppress("UNCHECKED_CAST")
    fun <T : Any> read(place: Settable<T>): T? = current(place.place) as T?

    fun evaluate(write: Write): EvaluatedWrite = evaluate { with(write) { run() } }

    fun evaluate(write: GuardedWrite): EvaluatedWrite = evaluate { with(write) { run() } }

    // Any exception crossing the extension boundary aborts the complete write.
    @Suppress("TooGenericExceptionCaught")
    private fun evaluate(body: GuardedTransaction.() -> Unit): EvaluatedWrite {
        val transaction = Evaluation()
        try {
            transaction.body()
            if (transaction.refusal == null) transaction.written().forEach { transaction.accept(it) }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (failure: Exception) {
            transaction.refuse(failure.message ?: "Transaction failed")
        }
        val changes = if (transaction.refusal == null) transaction.changes.toMap() else emptyMap()
        proposed.putAll(changes)
        return EvaluatedWrite(transaction.expected.toMap(), changes, transaction.refusal)
    }

    private inner class Evaluation :
        GuardedTransaction,
        ChangeScope {
        override fun applyChanges(changes: Changes) = apply.invoke(this, changes)

        override val now: Instant get() = this@WriteEvaluation.now
        override val random: Random by lazy { stableRandom(run.id) }
        val expected = mutableMapOf<Place, Any?>()
        val changes = mutableMapOf<Place, Any?>()
        var refusal: Refused? = null
            private set

        fun written(): List<StoredWrite> = changes.map { (place, value) -> StoredWrite(place, expected.getValue(place), value) }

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
        override fun <T : Any> read(place: Settable<T>): T? = changes.getOrElsePresent(place.place) { expect(place.place) } as T?

        override fun <T : Any> set(
            place: Settable<T>,
            value: T,
        ) {
            require(place.keysOf(value) == place.place.keys, "A stored record cannot change its owners")
            expect(place.place)
            changes[place.place] = value
        }

        override fun clear(place: Settable<*>) {
            expect(place.place)
            changes[place.place] = null
        }
    }
}

private inline fun Map<Place, Any?>.getOrElsePresent(
    key: Place,
    missing: () -> Any?,
): Any? = if (containsKey(key)) get(key) else missing()
