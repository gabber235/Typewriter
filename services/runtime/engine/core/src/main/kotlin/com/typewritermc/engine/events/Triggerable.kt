package com.typewritermc.engine.events

import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.events.Emitter
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Triggered
import com.typewritermc.events.Values
import com.typewritermc.formula.Var
import com.typewritermc.identity.Identity
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.stored.attempt
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterType
import kotlinx.coroutines.currentCoroutineContext

/** A sequence entry that links to the entries it triggers next. */
interface Triggerable : SequenceEntry {
    val changes: Var<Changes, InteractionContext>
    val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>>
    val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>>
}

@TypewriterType(id = "42acd219b1d145278e720afce69def49")
data class RefusedWrite(
    val message: String,
)

suspend fun Candidate<Triggerable>.fire() = finish(null)

suspend fun Triggered<Triggerable>.complete(selected: Collection<Ref<SequenceTriggers.Entry, SequenceEntry>>? = null) = finish(selected)

private suspend fun Values<Triggerable>.finish(selected: Collection<Ref<SequenceTriggers.Entry, SequenceEntry>>?) {
    val operation = changes()
    val result = if (operation == Changes.NONE) Committed else operation.attempt()
    val alternatives = if (result is Refused) refused() else emptySet()
    result.advance(
        context,
        alternatives.isNotEmpty(),
        next = { (selected ?: triggers()).fire(context, subject) },
        refused = { alternatives.fire(it, subject) },
        chat = { message ->
            val chain = currentCoroutineContext()[Emitter] as? EventRuntime.ChainEmitter
            subject?.let { chain?.chat(it)?.send(message) }
        },
    )
}

internal suspend fun Attempt.advance(
    context: Context,
    hasAlternative: Boolean,
    next: suspend () -> Unit,
    refused: suspend (Context) -> Unit,
    chat: suspend (String) -> Unit,
) {
    when {
        this !is Refused -> next()
        hasAlternative -> refused(context.with(RefusedWrite(message)))
        else -> chat(message)
    }
}

/**
 * Fires these links for [subject] with [context]; an entry that picks which of its links go on fires its chosen ones
 * this way. A link into an entry the chain's publication does not hold is skipped. A link listed several times starts
 * its entry that many times, while a start equal to one from another event in the same tick merges into it.
 */
suspend fun Collection<Ref<SequenceTriggers.Entry, SequenceEntry>>.fire(
    context: Context,
    subject: Identity?,
) {
    if (subject == null) return
    val chain =
        checkNotNull(currentCoroutineContext()[Emitter] as? EventRuntime.ChainEmitter) {
            "Links fire from after handlers and follow ups only."
        }
    chain.fire(map { it.target }, context, subject)
}
