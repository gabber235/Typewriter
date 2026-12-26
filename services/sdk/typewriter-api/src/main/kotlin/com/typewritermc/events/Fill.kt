package com.typewritermc.events

import com.typewritermc.authoring.BoundPath
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.coroutineContext

/**
 * Takes the value an event was sent for. The engine puts one in the coroutine context of every after run on an event that
 * was sent to it, so only a rule on such an event can answer one.
 */
interface FieldFiller : CoroutineContext.Element {
    fun fill(
        into: BoundPath<*>,
        value: Any?,
    )

    fun unavailable(reason: EventReason)

    override val key: CoroutineContext.Key<*> get() = Key

    companion object Key : CoroutineContext.Key<FieldFiller>
}

/**
 * Gives [value] for the field a panel user asked this event to fill. Call it from an after handler, once per event.
 *
 * Nothing is saved here. The panel engine that proved the user saves the value for them once the event has run, against
 * what they saw when they clicked, so a newer change of the field wins and the edit is theirs to undo. A rule that fails
 * after this call saves nothing.
 */
suspend fun <Value> BoundPath<Value>.fill(value: Value) = filler().fill(this, value)

/** Tells the user why there is no value for this field now. It counts as the one answer of the event, as [fill] does. */
@Suppress("UnusedReceiverParameter") // Only an event that names a field has one to be unavailable.
suspend fun BoundPath<*>.unavailable(reason: EventReason) = filler().unavailable(reason)

private suspend fun filler(): FieldFiller =
    checkNotNull(coroutineContext[FieldFiller]) { "A field is filled from an after handler of an event that was sent for it." }
