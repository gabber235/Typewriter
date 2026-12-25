package com.typewritermc.engine.events

import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.events.Emitter
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Triggered
import com.typewritermc.events.Values
import com.typewritermc.evidence.OccurrenceId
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

/** A sequence entry whose changes can be refused, and which then goes on through its [refused] links instead. */
interface Refusable : SequenceEntry {
    val refused: Set<Ref<SequenceTriggers.Entry, SequenceEntry>>
}

/** An entry that goes on through all of its [triggers]. */
interface Linking : Refusable {
    val triggers: Set<Ref<SequenceTriggers.Entry, SequenceEntry>>
}

/** An entry that makes its own [changes] before the chain goes on. */
interface Changing : Refusable {
    val changes: Var<Changes, InteractionContext>
}

/** An entry that makes its own changes and then goes on through all of its links. */
interface Triggerable :
    Linking,
    Changing

@TypewriterType(id = "42acd219b1d145278e720afce69def49")
data class RefusedWrite(
    val message: String,
)

suspend fun Candidate<Triggerable>.fire() = change { triggers() }

/** Starts the links that belong to [result], for an entry whose changes the realm already decided. */
suspend fun Candidate<Linking>.follow(result: Attempt) = advance(result) { triggers() }

/** Makes this step's changes and goes on through its links. */
suspend fun Triggered<Triggerable>.complete() = change { triggers() }

/** Makes this step's changes and goes on through the links it [selected]; one listed twice starts its entry twice. */
suspend fun Triggered<Changing>.complete(selected: Collection<Ref<SequenceTriggers.Entry, SequenceEntry>>) = change { selected }

private suspend fun Values<Changing>.change(next: suspend () -> Collection<Ref<SequenceTriggers.Entry, SequenceEntry>>) {
    val operation = changes()
    advance(if (operation == Changes.NONE) Committed else operation.attempt(), next)
}

private suspend fun Values<Refusable>.advance(
    result: Attempt,
    next: suspend () -> Collection<Ref<SequenceTriggers.Entry, SequenceEntry>>,
) {
    val alternatives = if (result is Refused) refused() else emptySet()
    val context = seeded()
    result.advance(
        context,
        alternatives.isNotEmpty(),
        next = { next().fire(context, subject) },
        refused = { alternatives.fire(it, subject) },
        chat = { message ->
            val chain = currentCoroutineContext()[Emitter] as? EventRuntime.ChainEmitter
            subject?.let { chain?.chat(it)?.send(message) }
        },
    )
}

/** This scope's context with the seed of the chain it goes on with: the one it runs in, or a new one of this entry. */
private fun Values<*>.seeded(): Context {
    val occurrence = context.get(OccurrenceId::class)
    val subject = subject
    if (occurrence == null || subject == null || context.get(ChainSeed::class) != null) return context
    return context.with(ChainSeed.of(occurrence, resource, subject))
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
 * its entry that many times, each rolling for itself, while a start equal to one from another event in the same tick
 * merges into it and rolls as that one does.
 */
suspend fun Collection<Ref<*, SequenceEntry>>.fire(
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
