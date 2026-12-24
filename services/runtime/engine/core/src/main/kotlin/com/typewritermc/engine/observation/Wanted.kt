package com.typewritermc.engine.observation

import com.typewritermc.engine.live.LiveProducers
import com.typewritermc.engine.live.accepts
import com.typewritermc.engine.live.entryClass
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import java.time.Instant
import kotlin.reflect.KClass

/**
 * Every live value of the type [declaration] whose keys include [bound]; none bound means all of the type. A key left
 * open must be a player, a connection, an engine or an entry: an engine knows which of those it has.
 */
data class LiveQuery<T : Live>(
    val declaration: String,
    val bound: Map<String, Identity> = emptyMap(),
)

/**
 * A live [value] with the engine it holds on. [since] is when it came to hold: as its producer tells it, or else since
 * its owner's session began. Neither demand nor a new reader changes it.
 */
data class Mirrored<out T : Live>(
    val value: T,
    val producer: EngineId,
    val since: Instant,
)

/** One thing an engine wants from the others. The same want of several readers is one row in the bucket. */
internal sealed interface Wanted {
    data class One(
        val key: LiveKey<*>,
    ) : Wanted

    data class Every(
        val query: LiveQuery<*>,
    ) : Wanted

    /** The shared events of class [event] about [subject]. */
    data class Events(
        val event: String,
        val subject: Identity,
    ) : Wanted
}

/** The name an event class has on every engine of a realm. */
internal val KClass<*>.wantedName: String get() = java.name

/** Whether an engine can tell on its own which identities of this kind there are. */
internal val KClass<*>.comesAndGoes: Boolean get() = this == Protagonist::class || this == Session::class || this == Engine::class

/**
 * Whether a value of this type is about somebody, so that one engine has it. One about content only is each engine's own
 * and never read from another.
 */
internal val LiveShape<*>.aboutSomebody: Boolean get() = inputs.any { (it.type.classifier as KClass<*>).comesAndGoes }

/** Whether every key [query] leaves open is one an engine can list. */
internal fun LiveShape<*>.canList(query: LiveQuery<*>): Boolean =
    inputs.all { it.name in query.bound || (it.type.classifier as KClass<*>).comesAndGoes || it.type.entryClass != null }

/**
 * Whether what another engine wants has the keys its live type declares: each once and of its declared kind, and all of
 * them for one value. A producer relies on that, as it does for a key built here. A type nothing here produces reaches
 * no producer, so it passes and is answered as unproduced.
 */
internal fun LiveProducers.canAnswer(wanted: Wanted): Boolean =
    when (wanted) {
        is Wanted.Events -> true
        is Wanted.One -> declares(wanted.key.declaration, wanted.key.identities) { it.inputs.size == wanted.key.keys.size }
        is Wanted.Every -> declares(wanted.query.declaration, wanted.query.bound) { it.canList(wanted.query) }
    }

private fun LiveProducers.declares(
    declaration: String,
    keys: Map<String, Identity>,
    complete: (LiveShape<*>) -> Boolean,
): Boolean {
    val shape = shape(declaration) ?: return !produces(declaration)
    val inputs = shape.inputs.associateBy { it.name }
    return keys.all { (role, identity) -> inputs[role]?.accepts(identity) == true } && complete(shape)
}
