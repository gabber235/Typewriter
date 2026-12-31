package com.typewritermc.engine.events

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.elements.Entry
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.engine.values.protagonist
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.events.Emitter
import com.typewritermc.events.Event
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Output
import com.typewritermc.events.RecordScope
import com.typewritermc.events.ResourceReader
import com.typewritermc.events.Supplied
import com.typewritermc.events.Triggered
import com.typewritermc.events.Values
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.formula.FilledInput
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Produces
import com.typewritermc.formula.Var
import com.typewritermc.formula.chain.ownField
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.setup.SetupHandle
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Kept
import com.typewritermc.stored.Refused
import com.typewritermc.stored.attempt
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.TypewriterTypeImports
import com.typewritermc.types.toSkir
import kotlinx.coroutines.currentCoroutineContext
import skirout.editor.v1.type_catalog.ValuePath
import skirout.editor.v1.typed_value.PortableValue

/** A sequence entry whose action or changes can be refused, and which then goes on through its [refused] links instead. */
interface Refusable : SequenceEntry {
    @Produces(Refusal::class)
    val refused: List<Link>
}

/** An entry that goes on through all of its [triggers]. */
interface Linking : Refusable {
    val triggers: List<Link>
}

/** An entry that makes its own [changes] before the chain goes on. */
interface Changing : Refusable {
    val changes: Var<Changes, InteractionContext>
}

/**
 * An entry a link may lead to. While its [condition] is not met it does not run: no action, no changes, and nothing behind
 * it. The engine checks that before a handler of the entry is asked, so a handler never has to.
 */
interface Triggerable : SequenceEntry {
    /** What every link into this entry fills in. The condition, the action, the changes and all behind it can read it. */
    val inputs: List<Parameter>
    val condition: Var<Boolean, InteractionContext>
}

/** An entry that does something: its action, then its own changes, and then it goes on through all of its links. */
interface ActionEntry :
    Triggerable,
    Linking,
    Changing

/** Declares [ActionEntry] here, for the actions of extensions: no entry of the engine itself is one. */
@TypewriterTypeImports(ActionEntry::class)
private object ActionTypeImports

/**
 * One way on from an entry, [to] another. A chain goes this way only while [condition] is met, which reads what the entry
 * before the link knows once its changes are made. Two links of one entry can lead to the same entry, so a link is told
 * apart by where it is stored, never by where it leads. Its [values] are what it fills in for the inputs of the entry it
 * leads to. They are worked out only when the chain goes this way, and read what [condition] reads.
 */
@TypewriterType(id = "01a2c5d8-3f10-7b64-8e21-9d4b7c60aa11")
data class Link(
    val to: Ref<SequenceTriggers.Entry, Triggerable>,
    val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    val values: List<FilledInput> = emptyList(),
)

/** A link to [entry] of a setup, a way that is possible while [condition] is met. */
fun linkTo(
    entry: SetupHandle<Triggerable>,
    condition: Var<Boolean, InteractionContext> = Var.Value(true),
): Link = Link(Ref(entry.id), condition)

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
suspend fun <E> Candidate<E>.fire(vararg outputs: Supplied<*>) where E : Linking, E : Changing {
    checkBegins()
    producing(outputs.asList()).goOn()
}

/**
 * Begins a chain through the links that belong to [result], for an entry whose changes the realm already decided, with
 * [outputs] for every entry after it.
 */
suspend fun Candidate<Linking>.follow(
    result: Attempt,
    vararg outputs: Supplied<*>,
) {
    checkBegins()
    val step = producing(outputs.asList())
    step.checkGiven(TRIGGERS)
    step.goOnAfter(result)
}

private suspend fun Values<Linking>.goOnAfter(result: Attempt) =
    advance(result) { leaving -> chain().goOn(leaving, LinkingFields.triggers.path) }

/**
 * As the other [follow], with what the realm gave for the links: each value by its name, as the text of a portable one. The
 * realm kept them under the publication of that moment, so only what the entry [still gives][stillGiven] goes along.
 */
@OptIn(GeneratedSdkApi::class)
internal suspend fun Candidate<Linking>.follow(
    result: Attempt,
    given: Map<String, String>,
) {
    checkBegins()
    val published = chain().published
    val values =
        if (given.isEmpty()) {
            emptyMap()
        } else {
            published.stillGiven(resource, given.mapValues { (_, value) -> PortableValue.serializer.fromJsonCode(value) })
        }
    published.chains?.requireGiven(resource, TRIGGERS, values)
    Candidate(resource, entry, priority, subject, context.producing(resource, values).givenFrom(resource, null), reader).goOnAfter(result)
}

/**
 * Begins a chain through [links], which this entry stores, with [outputs] for every entry after it. It is for an entry
 * that makes no changes of its own and decides itself which links go on, such as one with separate links for entering and
 * leaving. Links of another entry fail it, and so do outputs other than those the links declare.
 */
suspend fun Candidate<*>.fire(
    links: Collection<RecordScope<Link>>,
    vararg outputs: Supplied<*>,
) {
    checkBegins()
    val step = producing(outputs.asList())
    val places = step.places(links)
    step.checkGiven(places)
    chain().goOn(step, places)
}

/**
 * Makes this step's changes and goes on through its links, once its action is done. [outputs] are what the action gave,
 * for the changes and every entry after it. They take the place of all this entry gave on an earlier visit of the chain.
 * Outputs its links do not declare fail the step before it makes any change, and so does leaving out one they promise.
 */
suspend fun <E> Triggered<E>.complete(vararg outputs: Supplied<*>) where E : Linking, E : Changing = producing(outputs.asList()).goOn()

/**
 * As the other [complete], through those of [links] that [pick] takes. It is asked once the changes are made, and gets only
 * the links whose condition is met, so it never picks a way that is not possible. One it gives twice starts its entry twice.
 */
suspend fun Triggered<Changing>.complete(
    links: Collection<RecordScope<Link>>,
    vararg outputs: Supplied<*>,
    pick: suspend (possible: List<RecordScope<Link>>) -> Collection<RecordScope<Link>>,
) {
    val step = producing(outputs.asList())
    val places = step.places(links)
    step.checkGiven(places)
    step.change({ places }) { leaving ->
        chain().goOn(leaving, places) { possible ->
            val offered = possible.associateBy { place -> links.first { it.recordPath == place } }
            pick(
                offered.keys.toList(),
            ).map { checkNotNull(offered[it]) { "The entry ${resource.resource.value} picks a link it was not offered." } }
        }
    }
}

/**
 * As the other [complete], but goes on through the links once for each of [players], for whom all that is behind them then
 * runs. Its links have to give that player, which [runsForPlayer] declares. The changes are made once, before that and for
 * whom the chain ran so far. Each way goes on where its player is, and ends when they are on no engine, which holds up none
 * of the others.
 */
suspend fun <E> Triggered<E>.completeForEach(
    players: Collection<Protagonist>,
    vararg outputs: Supplied<*>,
) where E : Linking, E : Changing {
    val step = producing(outputs.asList())
    val listed = players.distinct()
    listed.firstOrNull()?.let { one ->
        chain().published.chains?.requireGiven(resource, TRIGGERS, step.given + (protagonistOutput.name to one))
    }
    val field = LinkingFields.triggers.path
    step.change({ links(step, field) }) { leaving -> chain().goOnForEach(leaving, field, listed) }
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
) {
    val step = producing(outputs.asList())
    step.divert(Refusal(message, RefusalStage.Action), step.given)
}

private suspend fun <E> Values<E>.goOn() where E : Linking, E : Changing {
    checkGiven(TRIGGERS)
    val field = LinkingFields.triggers.path
    change({ links(this@goOn, field) }) { leaving -> chain().goOn(leaving, field) }
}

/** Makes the changes of this step, and then goes on through [links] as [next] does with what is leaving it. */
private suspend fun Values<Changing>.change(
    links: WaysOn.() -> List<ValuePath>,
    next: suspend (leaving: Values<*>) -> Unit,
) {
    // Refused changes go on through the refused links, so what those promise has to be here before anything changes.
    val refused = RefusableFields.refused.path
    chain().checkLinks(this) { links() + links(this@change, refused) }
    chain().published.chains?.requireGiven(resource, REFUSED, passedOn() + (refusalOutput.name to Refusal("", RefusalStage.Changes)))
    advance(made(changes()), next)
}

/** Makes [changes], and waits for the realm when a link or an entry behind this one reads what they keep. */
private suspend fun Values<*>.made(changes: Changes): Attempt {
    if (changes == Changes.NONE) return Committed
    val keeps =
        chain()
            .published.values
            ?.execution
            ?.keepsOf(resource.resource.toSkir())
            .orEmpty()
    return changes.copy(keeps = keeps).attempt()
}

/** This step on its way out, with what its changes [kept] and it [still gives][stillGiven], beside all it gave. */
private suspend fun Values<Refusable>.leaving(kept: Kept): Values<*> =
    GoingOn(this, context.producing(resource, given + chain().published.stillGiven(resource, kept.values)))

private suspend fun Values<Refusable>.advance(
    result: Attempt,
    next: suspend (leaving: Values<*>) -> Unit,
) {
    val leaving = if (result is Kept) leaving(result) else this
    result.advance(next = { next(leaving) }, refused = { divert(it, passedOn()) })
}

/** Goes on through the refused links with [refusal] and [outputs], or tells the player when there are none. */
private suspend fun Values<Refusable>.divert(
    refusal: Refusal,
    outputs: Map<String, Any>,
) {
    val chain = chain()
    val given = outputs + (refusalOutput.name to refusal)
    chain.published.chains?.requireGiven(resource, REFUSED, given)
    chain.refused(resource, refusal.stage, subject)
    val hasLinks = chain.goOn(GoingOn(this, context.producing(resource, given)), RefusableFields.refused.path)
    if (!hasLinks) subject?.let { chain.chat(it)?.send(refusal.message) }
}

private val TRIGGERS = Linking::triggers.name
private val REFUSED = Refusable::refused.name

/** What this entry gave on this visit. */
private val Values<*>.given: Map<String, Any> get() = context.outputs[resource].orEmpty()

/** What this entry gave that its refused links declare. An action that was done can give more than a refusal passes on. */
private suspend fun Values<Refusable>.passedOn(): Map<String, Any> = chain().published.chains?.passedOn(resource, REFUSED, given) ?: given

private suspend fun Values<*>.checkGiven(field: String) {
    chain().published.chains?.requireGiven(resource, field, given)
}

private suspend fun Values<*>.checkGiven(links: Collection<ValuePath>) {
    val chains = chain().published.chains ?: return
    links.mapTo(linkedSetOf()) { it.ownField }.forEach { chains.requireGiven(resource, it, given) }
}

/** Where this entry stores each of [links], once it is certain that they are its own. */
private fun Values<*>.places(links: Collection<RecordScope<Link>>): List<ValuePath> =
    links.map { link ->
        check((link.recordRoot as? Values<*>)?.resource == resource) {
            "The entry ${resource.resource.value} goes on through a link of another entry."
        }
        link.recordPath
    }

private suspend fun Candidate<*>.checkBegins() {
    chain().published.chains?.requireBeginning(resource)
}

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

/** A result still on its way counts as made, so a refusal that arrives later never takes the chain back. */
internal suspend fun Attempt.advance(
    next: suspend () -> Unit,
    refused: suspend (Refusal) -> Unit,
) {
    if (this is Refused) refused(Refusal(message, RefusalStage.Changes)) else next()
}

/** Which of the possible links an entry goes on through, each by the place it is stored at. */
internal typealias Pick = suspend (possible: List<ValuePath>) -> Collection<ValuePath>

/**
 * The entry of [step] on its way out: what the conditions of its links read, with [context] and all it gave by then. It goes
 * on for [subject], who [is another][isAnother] player than it ran for when the entry gave each way one of its own.
 */
internal class GoingOn(
    private val step: Values<*>,
    context: Context = step.context,
    override val subject: Identity? = step.subject,
    val isAnother: Boolean = false,
) : Values<Resource> {
    override val resource: ResourceIdentity<Resource> get() = step.resource

    @GeneratedSdkApi
    override val reader: ResourceReader get() = step.reader

    /** With the seed of the chain it goes on with: the one it runs in, or a new one of this entry. */
    override val context: Context = context.seeded()

    private fun Context.seeded(): Context {
        if (get(ChainSeed::class) != null) return this
        val occurrence = checkNotNull(get(OccurrenceId::class)) { "A chain begins with something that happened." }
        val seeded = with(ChainSeed.of(occurrence, step.resource, step.subject))
        val event = all.firstNotNullOfOrNull { it as? Event } ?: return seeded
        return seeded.with(event.beginsAt(step.resource))
    }

    /** This way out as the entry gives it to [player], with chances of their own when the chain ran for somebody else. */
    fun givenTo(player: Protagonist): GoingOn {
        val given = context.producing(resource, context.outputs[resource].orEmpty() + (protagonistOutput.name to player))
        if (player == subject?.protagonist) return GoingOn(step, given)
        return GoingOn(step, given.with(checkNotNull(given.get(ChainSeed::class)).about(player)), player, isAnother = true)
    }
}

internal suspend fun chain(): EventRuntime.ChainEmitter =
    checkNotNull(currentCoroutineContext()[Emitter] as? EventRuntime.ChainEmitter) {
        "Links fire from after handlers and follow ups only."
    }
