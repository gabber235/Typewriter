package com.typewritermc.engine.events

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.elements.Entry
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.events.Emitter
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Output
import com.typewritermc.events.Supplied
import com.typewritermc.events.Triggered
import com.typewritermc.events.Values
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.formula.Produces
import com.typewritermc.formula.Var
import com.typewritermc.identity.Identity
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import com.typewritermc.stored.attempt
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterType
import kotlinx.coroutines.currentCoroutineContext

/** A sequence entry whose action or changes can be refused, and which then goes on through its [refused] links instead. */
interface Refusable : SequenceEntry {
    @Produces(Refusal::class)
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

/** Why an entry went on through its refused links: [message] is for the player, and [stage] says what had happened by then. */
@TypewriterType(id = "42acd219b1d145278e720afce69def49")
data class Refusal(
    val message: String,
    val stage: RefusalStage,
)

/** How far an entry was when it was refused. */
@TypewriterType(id = "9d3f61c27b0e4c58a1f4e2867bd05a93")
enum class RefusalStage {
    /** Its action was not done, and it made no changes. */
    Action,

    /** Its action was done, and its changes were not made. */
    Changes,
}

/** What every entry produces on its refused links, beside what its step gave. No other output may take its name. */
val refusalOutput: Output<Refusal> get() = RefusableOutputs.refusal

/**
 * Makes this entry's changes and goes on through its links, with [outputs] for the changes and every entry after it. This
 * begins a chain, which only an entry of a type registered with `begins` can.
 */
suspend fun Candidate<Triggerable>.fire(vararg outputs: Supplied<*>) {
    checkBegins()
    producing(outputs.asList()).goOn()
}

/** Begins a chain through the links that belong to [result], for an entry whose changes the realm already decided. */
suspend fun Candidate<Linking>.follow(result: Attempt) {
    checkBegins()
    val step = producing(emptyList())
    val next = step.triggers()
    step.checkGiven(TRIGGERS)
    step.checkLinks(next)
    step.advance(result, next)
}

/**
 * Begins a chain through [links], which this entry stores, with [outputs] for every entry after it. It is for an entry
 * that makes no changes of its own and decides itself which links go on, such as one with separate links for entering and
 * leaving. Links this entry does not store fail it, and so do outputs other than those the links declare.
 */
suspend fun Candidate<*>.fire(
    links: Collection<Ref<*, SequenceEntry>>,
    vararg outputs: Supplied<*>,
) {
    checkBegins()
    val step = producing(outputs.asList())
    step.checkGiven(links)
    links.fire(step.context, subject, resource.path)
}

/**
 * Makes this step's changes and goes on through its links, once its action is done. [outputs] are what the action gave,
 * for the changes and every entry after it. They take the place of all this entry gave on an earlier visit of the chain.
 * Outputs its links do not declare fail the step before it makes any change, and so does leaving out one they promise.
 */
suspend fun Triggered<Triggerable>.complete(vararg outputs: Supplied<*>) = producing(outputs.asList()).goOn()

/** As the other [complete], through the links it [selected]; one listed twice starts its entry twice. */
suspend fun Triggered<Changing>.complete(
    selected: Collection<Ref<SequenceTriggers.Entry, SequenceEntry>>,
    vararg outputs: Supplied<*>,
) {
    val step = producing(outputs.asList())
    step.checkGiven(selected)
    step.change(selected)
}

/**
 * Ends this step because its action could not be done, for a reason the creator can plan for, such as a full inventory. It
 * makes no changes and goes on through its refused links, which read [message] and [outputs]; without such links the
 * player is told. Call it before the action had an effect, and return after it. Anything unexpected is thrown instead,
 * which fails the step and starts no links.
 */
suspend fun Triggered<Refusable>.refuse(
    message: String,
    vararg outputs: Supplied<*>,
) = producing(outputs.asList()).divert(Refusal(message, RefusalStage.Action), outputs.asList())

private suspend fun Values<Triggerable>.goOn() {
    val next = triggers()
    checkGiven(TRIGGERS)
    checkLinks(next)
    change(next)
}

private suspend fun Values<Changing>.change(next: Collection<Ref<*, SequenceEntry>>) {
    // Refused changes go on through the refused links, so what those promise has to be here before anything changes.
    checkLinks(refused())
    chain().published.chains?.requireGiven(resource, REFUSED, passedOn() + refusalOutput.of(Refusal("", RefusalStage.Changes)))
    val operation = changes()
    advance(if (operation == Changes.NONE) Committed else operation.attempt(), next)
}

private suspend fun Values<Refusable>.advance(
    result: Attempt,
    next: Collection<Ref<*, SequenceEntry>>,
) {
    result.advance(next = { next.fire(seeded(), subject, resource.path) }, refused = { divert(it, passedOn()) })
}

/** Goes on through the refused links with [refusal] and [outputs], or tells the player when there are none. */
private suspend fun Values<Refusable>.divert(
    refusal: Refusal,
    outputs: List<Supplied<*>>,
) {
    val chain = chain()
    val given = outputs + refusalOutput.of(refusal)
    chain.published.chains?.requireGiven(resource, REFUSED, given)
    chain.refused(resource, refusal.stage, subject)
    val alternatives = refused()
    if (alternatives.isEmpty()) {
        subject?.let { chain.chat(it)?.send(refusal.message) }
        return
    }
    checkLinks(alternatives)
    alternatives.fire(seeded().producing(resource, given), subject, resource.path)
}

private val TRIGGERS = Linking::triggers.name
private val REFUSED = Refusable::refused.name

/** What this entry gave on this visit. */
private val Values<*>.given: List<Supplied<*>>
    get() =
        context.outputs[resource]
            .orEmpty()
            .values
            .toList()

/** What this entry gave that its refused links declare. An action that was done can give more than a refusal passes on. */
private suspend fun Values<Refusable>.passedOn(): List<Supplied<*>> = chain().published.chains?.passedOn(resource, REFUSED, given) ?: given

private suspend fun Values<*>.checkGiven(field: String) {
    chain().published.chains?.requireGiven(resource, field, given)
}

private suspend fun Values<*>.checkGiven(links: Collection<Ref<*, SequenceEntry>>) {
    chain().published.chains?.requireGiven(resource, targets(links), given)
}

private suspend fun Values<*>.checkLinks(links: Collection<Ref<*, SequenceEntry>>) {
    chain().published.chains?.requireLinked(resource, targets(links))
}

private suspend fun Candidate<*>.checkBegins() {
    chain().published.chains?.requireBeginning(resource)
}

/** The entries [links] lead to from this one, which sit in the same instance as it. */
private fun Values<*>.targets(links: Collection<Ref<*, SequenceEntry>>): List<ResourceIdentity<SequenceEntry>> =
    links.map { ResourceIdentity(it.target, resource.path) }

/** This step once it gave [outputs], which replace all its entry gave before. */
@OptIn(GeneratedSdkApi::class)
private fun <E : Entry> Triggered<E>.producing(outputs: List<Supplied<*>>): Triggered<E> =
    Triggered(event, context.producing(resource, outputs).givenFrom(resource, null), reader)

/** As the other [producing]. What an entry about an event gives is of that event, so it came from the same engine. */
@OptIn(GeneratedSdkApi::class)
private fun <E : Entry> Candidate<E>.producing(outputs: List<Supplied<*>>): Candidate<E> {
    val origin = if (outputs.isEmpty()) null else context.get(EventOrigin::class)
    return Candidate(resource, entry, priority, subject, context.producing(resource, outputs).givenFrom(resource, origin), reader)
}

/** This scope's context with the seed of the chain it goes on with: the one it runs in, or a new one of this entry. */
private fun Values<*>.seeded(): Context {
    val occurrence = context.get(OccurrenceId::class)
    val subject = subject
    if (occurrence == null || subject == null || context.get(ChainSeed::class) != null) return context
    return context.with(ChainSeed.of(occurrence, resource, subject))
}

/** A result still on its way counts as made, so a refusal that arrives later never takes the chain back. */
internal suspend fun Attempt.advance(
    next: suspend () -> Unit,
    refused: suspend (Refusal) -> Unit,
) {
    if (this is Refused) refused(Refusal(message, RefusalStage.Changes)) else next()
}

/**
 * Fires these links in the instance [path] for [subject] with [context]. Nothing here checks that an entry stores them or
 * gives what they declare, so no extension can call it: an entry after an unchecked link could miss what its formulas
 * count on. A link into an entry the chain's publication does not hold is skipped. A link listed several times starts its
 * entry that many times, each rolling for itself, while a start equal to one from another event in the same tick merges
 * into it and rolls as that one does.
 */
internal suspend fun Collection<Ref<*, SequenceEntry>>.fire(
    context: Context,
    subject: Identity?,
    path: InstancePath = InstancePath(),
) {
    if (subject == null) return
    chain().fire(map { ResourceIdentity(it.target, path) }, context, subject)
}

private suspend fun chain(): EventRuntime.ChainEmitter =
    checkNotNull(currentCoroutineContext()[Emitter] as? EventRuntime.ChainEmitter) {
        "Links fire from after handlers and follow ups only."
    }
