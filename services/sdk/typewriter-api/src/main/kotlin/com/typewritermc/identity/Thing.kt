package com.typewritermc.identity

import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType

/**
 * One of what a [variable] with fields keeps, such as one party or the stats of one player: which one is said by its
 * [keys], sorted by what they are called, and it is the same one for ever. Its fields are stored apart, so holding a thing never holds a
 * copy of them. [K] tells the things of one variable from those of another where a type is written.
 */
@TypewriterType(id = "9d4e2a7b6c1f4830b5e7a9c0d3f16b58")
data class Thing<out K>(
    val variable: ResourceId,
    val keys: List<ThingKey>,
) : Identity

/** What one key of a [Thing] says. [called] is what the rows of its variable call that key. */
@TypewriterType(id = "2b8c6f0e4d1a49b7a3f5e9d7c0b8a641")
abstract class ThingKey {
    abstract val called: String
}

/** A key that ends, and the thing with it. */
@TypewriterType(id = "f47a1c9e5b2d4c08917e6d3a0f8b5c72")
data class OwningKey(
    override val called: String,
    val owner: Identity,
) : ThingKey()

/** Text, a number or another key that never ends, as the [value] that is stored for it, written as JSON. */
@TypewriterType(id = "6e3d0b8f7a9c4512bd4f1e2c9a7058e6")
data class PlainKey(
    override val called: String,
    val value: String,
) : ThingKey()

/** The identities among the keys of a thing and whatever those rest on in turn. It ends with any of them. */
val Identity.restsOn: Set<Identity>
    get() =
        (this as? Thing<*>)?.keys.orEmpty().filterIsInstance<OwningKey>().flatMapTo(linkedSetOf()) { key ->
            key.owner.restsOn + key.owner
        }
