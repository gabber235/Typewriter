package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.ItemMismatch

/** Stops a translation that would change what an item holds, with every [problems] it found and where each one is. */
class Unfaithful(
    val problems: List<ItemMismatch>,
    cause: Throwable? = null,
) : RuntimeException(problems.joinToString { (it.path + it.reason).joinToString(": ") }, cause)

/** Stops a translation because of [reason], which the creator reads. */
fun refuse(
    reason: String,
    cause: Throwable? = null,
): Nothing = throw Unfaithful(listOf(ItemMismatch(emptyList(), reason)), cause)

/** Runs [create] and turns a value its type does not allow into a refusal. */
internal inline fun <T> allowed(create: () -> T): T =
    try {
        create()
    } catch (invalid: IllegalArgumentException) {
        refuse(invalid.message ?: "This value is not allowed.", invalid)
    }

/** Runs [translate] for the part of an item at [step], so a refusal says where it is. */
internal inline fun <T> at(
    step: String,
    translate: () -> T,
): T =
    try {
        allowed(translate)
    } catch (refusal: Unfaithful) {
        throw Unfaithful(refusal.problems.map { it.copy(path = listOf(step) + it.path) }, refusal)
    }

/** Finds every problem of an item at once instead of only the first. */
internal class Problems {
    private val found = mutableListOf<ItemMismatch>()

    fun <T : Any> attempt(
        step: String,
        translate: () -> T,
    ): T? =
        try {
            at(step, translate)
        } catch (refusal: Unfaithful) {
            found += refusal.problems
            null
        }

    fun requireNone() {
        if (found.isNotEmpty()) throw Unfaithful(found.toList())
    }
}
