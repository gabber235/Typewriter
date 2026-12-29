package com.typewritermc.stored

import com.typewritermc.identity.Identity
import com.typewritermc.identity.OwningKey
import com.typewritermc.identity.OwningKeyDefinition
import com.typewritermc.identity.Thing
import com.typewritermc.identity.ThingDefinition
import com.typewritermc.identity.restsOn
import com.typewritermc.types.field
import com.typewritermc.types.unwrapNamed
import skirout.editor.v1.stored.StoredKeyValue
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.typed_value.PortableValue

// What goes when a thing ends: its own row, every row with it among its keys, and every mention of it in another row.

/** One [thing] a write ended, whose fields were in the row at [row]. */
data class Ending(
    val thing: Thing<*>,
    val row: Place,
) {
    /** Whether the row at [place] goes with it. */
    fun takes(place: Place): Boolean = place == row || place.keys.values.any { it.restsOn(thing) }
}

private fun KeyValue.restsOn(thing: Thing<*>): Boolean =
    when (this) {
        is Owner.One -> identity == thing || thing in identity.restsOn
        is Owner.Group -> identities.any { it == thing || thing in it.restsOn }
        is KeyValue.Plain -> false
    }

/** Knows the types of what is stored, which a write needs when it [ends][ThingTransaction.end] something. */
interface Mentions {
    /** The rows this write has to empty itself because they mention [thing]. */
    fun of(thing: Thing<*>): Collection<Place>

    /** [value], as the row at [place] keeps it, without each mention of [thing], or null when nothing is left of it. */
    fun without(
        thing: Thing<*>,
        place: Place,
        value: Any,
    ): Any?

    /** Nothing mentions a thing here. */
    data object None : Mentions {
        override fun of(thing: Thing<*>): Collection<Place> = emptyList()

        override fun without(
            thing: Thing<*>,
            place: Place,
            value: Any,
        ): Any = value
    }
}

/** A write that can also list what is stored, make things and end them, as [Changes] do. */
interface ThingTransaction : GuardedTransaction {
    /**
     * The rows that have the keys of [within], as changed so far, and maybe not those that hold something else than [holding].
     * They are no reads of this write, so it does not depend on what each of them says.
     */
    fun rows(
        within: Place,
        holding: DataValue?,
    ): Map<Place, Any>

    /** What the next thing made at [origin] is called. The same write calls it the same on every host. */
    fun nextId(origin: String): String

    /**
     * Ends [thing], whose fields are in the row at [row]: that row goes, each row with it among its keys goes, and every
     * other row loses its mentions of it. What this write does after it stays.
     */
    fun end(
        thing: Thing<*>,
        row: Place,
    )

    /** Gives whoever makes this write [value] by the name [name]. */
    fun keep(
        name: String,
        value: PortableValue,
    )
}

private const val RESTS_ON = "^"

/** The identities among the keys of this thing and whatever those rest on in turn, each as [StoredCodec.encode] gives it. */
fun DataValue.restsOn(): Set<DataValue> {
    if (!isThing) return emptySet()
    val keys = part(Thing<*>::keys.name)?.unwrapNamed() as? DataValue.ListValueWrapper
    return keys?.value?.items.orEmpty().flatMapTo(linkedSetOf()) { item ->
        val key = item.value as? DataValue.NamedWrapper
        val owner = key?.takeIf { it.value.actualType.definition == OwningKeyDefinition.id }?.part(OwningKey::owner.name)
        if (owner == null) emptySet() else owner.restsOn() + owner
    }
}

private fun DataValue.part(name: String): DataValue? = (unwrapNamed() as? DataValue.RecordWrapper)?.field(name)

/** Whether this stored identity is a thing of a variable, which ends when it is dropped and has no lifetime. */
val DataValue.isThing: Boolean get() = (this as? DataValue.NamedWrapper)?.value?.actualType?.definition == ThingDefinition.id

/** Whether the row at this place goes when the stored [thing] ends, whose own row is at [row]. */
fun StoredPlace.goesWith(
    thing: DataValue,
    row: StoredPlace,
): Boolean = this == row || identities.any { it == thing || thing in it.restsOn() }

/** The stored identities among the keys of this row. */
internal val StoredPlace.identities: List<DataValue>
    get() =
        keys.flatMap { key ->
            when (val value = key.value) {
                is StoredKeyValue.OneWrapper -> listOf(value.value)
                is StoredKeyValue.GroupWrapper -> value.value
                is StoredKeyValue.PlainWrapper -> emptyList()
                is StoredKeyValue.Unknown -> error("Unknown stored key")
            }
        }

/** What a row that mentions this stored identity is found by when it ends, or something it rests on does. */
fun DataValue.mentionedAs(): Set<String> = restsOn().mapTo(linkedSetOf(json)) { mentionOfResting(it.json) }

/** What finds the mentions of the things that rest on the identity that is stored as [identity], written as JSON. */
fun mentionOfResting(identity: String): String = RESTS_ON + identity

/** What finds the mentions that go when this stored identity ends: of itself, and of the things that rest on it. */
fun DataValue.mentionsOnEnd(): Set<String> = setOf(json, mentionOfResting(json))

private val DataValue.json: String get() = DataValue.serializer.toJsonCode(this)
