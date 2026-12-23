package com.typewritermc.live

import com.typewritermc.events.EnginePart
import com.typewritermc.events.RuleInput
import com.typewritermc.identity.Identity
import com.typewritermc.stored.Because
import com.typewritermc.types.TypewriterRecordContract
import kotlin.reflect.KType

/**
 * A value that exists only while an engine runs, such as a player's health. Its [com.typewritermc.stored.Key] fields
 * name whose value it is, and the first of them owns it. A `@Rule` on an event returns it, and runs only for the keys
 * something reads. Its own equality decides what counts as a change, so it is a snapshot: its properties are `val`,
 * and what they hold must not change later either, which the build cannot check.
 *
 * ```kotlin
 * data class Health(@Key val player: Protagonist, val value: Double) : Live
 *
 * @Rule
 * fun Tick<EveryTick>.health(player: PaperPlayerState) = Health(player.protagonist, player.health)
 * ```
 */
@TypewriterRecordContract
interface Live

/** One live value: its type's [declaration] and every key by name. KSP generates a function per type that builds it. */
data class LiveKey<T : Live>(
    val declaration: String,
    val keys: Map<String, Any>,
) {
    /** The keys that can come and go. A place in content is a key too, but no identity. */
    val identities: Map<String, Identity> = keys.entries.mapNotNull { (name, key) -> (key as? Identity)?.let { name to it } }.toMap()

    init {
        require(identities.isNotEmpty()) { "A live value needs a key" }
    }

    /** Who the value belongs to: the first identity its type declares. */
    val owner: Identity get() = identities.values.first()
}

/** What a read of a live value gives once it is known. Not known yet is no answer, never one of these. */
sealed interface LiveAnswer<out T> {
    data class Present<T>(
        val value: T,
    ) : LiveAnswer<T>

    /** There is no value: a writer said so ([Because.Value]), or this engine does not track the key ([Because.Tracking]). */
    data class Absent(
        val because: Because,
    ) : LiveAnswer<Nothing>
}

/** The value, or null when there is none. */
fun <T : Any> LiveAnswer<T>.orNull(): T? = (this as? LiveAnswer.Present)?.value

/** What an engine knows of one live type without reflection. KSP generates one per type. */
interface LiveShape<T : Live> : EnginePart {
    val type: KType
    val declaration: String

    /** The keys in declared order; the first owns the value. */
    val inputs: List<RuleInput>

    fun key(value: T): LiveKey<T>
}
