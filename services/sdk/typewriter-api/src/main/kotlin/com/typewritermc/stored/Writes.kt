package com.typewritermc.stored

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.events.RetainedResult
import com.typewritermc.identity.Identity
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterRecordContract
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValuePath
import skirout.editor.v1.typed_value.PortableValue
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

/** What one key of a row says, which is the same row for ever. */
sealed interface KeyValue {
    /** Text, a number or another value that never ends, so it owns nothing. */
    data class Plain(
        val value: DataValue,
    ) : KeyValue {
        init {
            problem(value)?.let { throw IllegalArgumentException(it) }
        }

        companion object {
            /** The longest text a key holds. A row is found by its keys, which the database limits. */
            const val LONGEST_TEXT = 256

            /**
             * What is wrong with [value] as a key, in words for a creator, or null when it can be one. Text is kept exactly
             * as it is, so two texts that differ in anything are two rows. Broken text could not be told apart once it is
             * sent, so that is no key.
             */
            fun problem(value: DataValue): String? {
                val texts = value.texts()
                return when {
                    texts.any { it.length > LONGEST_TEXT } -> "A text of more than $LONGEST_TEXT characters cannot be a key."
                    texts.any { !it.isWellFormed() } -> "This text holds half a character, so it cannot be a key."
                    else -> null
                }
            }
        }
    }
}

private fun DataValue.texts(): List<String> =
    when (this) {
        is DataValue.StringValueWrapper -> listOf(value)
        is DataValue.NamedWrapper -> value.payload.texts()
        is DataValue.RecordWrapper -> value.fields.flatMap { it.value.texts() }
        else -> emptyList()
    }

private fun String.isWellFormed(): Boolean = Charsets.UTF_8.newEncoder().canEncode(this)

/** A key that owns its row, which goes when one of these identities ends. */
sealed interface Owner : KeyValue {
    /** The key as the property of a stored record holds it. */
    val held: Any

    data class One(
        val identity: Identity,
    ) : Owner {
        override val held get() = identity
    }

    data class Group(
        val identities: Set<Identity>,
    ) : Owner {
        override val held get() = identities
    }

    companion object {
        /** The key a stored record holds as [value]. */
        fun of(value: Any?): Owner =
            when (value) {
                is Identity -> {
                    One(value)
                }

                is Set<*> -> {
                    Group(
                        value.mapTo(linkedSetOf()) { requireNotNull(it as? Identity) { "A stored key must contain identities" } },
                    )
                }

                else -> {
                    error("A stored key must be an identity")
                }
            }
    }
}

typealias Keys = Map<String, KeyValue>

/**
 * What the only key of a variable is called in its rows, so Kotlin finds a row without reading the content. Of several keys
 * each is called by its place in the list. No row holds the name a creator gave a key, so they can rename it.
 */
const val ONLY_KEY = "key"

data class Place(
    val declaration: Declaration,
    val keys: Keys,
    val path: ValuePath,
) {
    /** Whether [row] has every key of this, which may leave some out. */
    fun covers(row: Place): Boolean =
        declaration == row.declaration && path == row.path && keys.all { (role, key) -> row.keys[role] == key }
}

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

/** Changes the realm made, with the [values] they [keep][Changes.keeps], by name. */
data class Kept(
    val values: Map<String, PortableValue>,
) : Attempt {
    override suspend fun await(): Decision = Committed

    override fun onDecided(then: (Decision) -> Unit) = then(Committed)
}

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
