package com.typewritermc.stored

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.events.RetainedResult
import com.typewritermc.identity.Identity
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterRecordContract
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import skirout.editor.v1.type_catalog.ValuePath
import java.time.Instant
import java.util.UUID
import kotlin.random.Random

/** A persistent record. Its key fields identify and own one row. */
@TypewriterRecordContract
interface Stored : RetainedResult

@Target(AnnotationTarget.VALUE_PARAMETER, AnnotationTarget.PROPERTY)
@Retention(AnnotationRetention.BINARY)
annotation class Key

@Target(AnnotationTarget.FUNCTION)
@Retention(AnnotationRetention.BINARY)
annotation class Transaction

sealed interface Declaration {
    data object Published : Declaration

    data class Declared(
        val type: String,
    ) : Declaration

    data class Content(
        val resource: ResourceId,
        val path: ValuePath,
    ) : Declaration
}

sealed interface Owner {
    data class One(
        val identity: Identity,
    ) : Owner

    data class Group(
        val identities: Set<Identity>,
    ) : Owner
}

typealias Keys = Map<String, Owner>

data class Place(
    val declaration: Declaration,
    val keys: Keys,
    val path: ValuePath,
)

data class PlaceQuery(
    val declaration: Declaration,
    val partial: Keys,
)

/** A typed address. Generated accessors also check ownership when a record is replaced. */
class Settable<T : Any>
    @GeneratedSdkApi
    constructor(
        val place: Place,
        internal val keysOf: (T) -> Keys,
    )

/**
 * One evaluation of a write. Its [id] is what the write rolls from, so every evaluation of the same write is given the
 * same one, on whichever host. [now] is the time of this evaluation alone.
 */
data class WriteRun(
    val id: String,
    val now: Instant,
) {
    companion object {
        /** The first evaluation of a new write. */
        fun first(now: Instant = Instant.now()): WriteRun = WriteRun(UUID.randomUUID().toString(), now)
    }
}

interface WriteContext {
    /** The time of this evaluation. A moment to store is counted from here. */
    val now: kotlin.time.Instant

    /** Chance that stays the same when this write is predicted, tried again or sent again. */
    val random: Random

    fun <T : Any> read(place: Settable<T>): T?

    fun <T : Any> set(
        place: Settable<T>,
        value: T,
    )

    fun clear(place: Settable<*>)
}

interface GuardedTransaction : WriteContext {
    fun require(
        condition: Boolean,
        message: String? = null,
    )
}

/** A portable transaction returned by a rule whose effects commit with its durable work. */
@TypewriterRecordContract
interface StoredCall

@TypewriterRecordContract
interface Write : StoredCall {
    fun WriteContext.run()
}

@TypewriterRecordContract
interface GuardedWrite : StoredCall {
    fun GuardedTransaction.run()
}

sealed interface Attempt {
    suspend fun await(): Decision

    /** Calls [then] once the decision is known, at once when it is, and never when it stays unknown. Nothing waits for it. */
    fun onDecided(then: (Decision) -> Unit)
}

sealed interface Decision : Attempt {
    override suspend fun await(): Decision = this

    override fun onDecided(then: (Decision) -> Unit) = then(this)
}

data object Committed : Decision

data class Refused(
    val message: String,
) : Decision

class Local(
    private val result: Deferred<Decision>,
) : Attempt {
    override suspend fun await(): Decision = result.await()

    @OptIn(ExperimentalCoroutinesApi::class)
    override fun onDecided(then: (Decision) -> Unit) {
        result.invokeOnCompletion { failure -> if (failure == null) then(result.getCompleted()) }
    }
}
