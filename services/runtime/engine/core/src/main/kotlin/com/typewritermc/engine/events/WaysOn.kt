package com.typewritermc.engine.events

import com.typewritermc.authoring.append
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.elements.Entry
import com.typewritermc.engine.evidence.OccurrenceEvidence
import com.typewritermc.engine.values.AppliedContent
import com.typewritermc.engine.values.EntryValueReader
import com.typewritermc.engine.values.FormulaReadException
import com.typewritermc.engine.values.PROTAGONIST
import com.typewritermc.engine.values.ReadAtOnce
import com.typewritermc.engine.values.protagonist
import com.typewritermc.events.Context
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.Values
import com.typewritermc.evidence.ChainRoot
import com.typewritermc.evidence.EvidenceReasons
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.formula.FilledInputFields
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.InputValueFields
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.chain.identity
import com.typewritermc.identity.Identity
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toSkir
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import java.util.logging.Level
import java.util.logging.Logger

/**
 * Finds where a chain goes on to, in one [read] of the graph: all it finds is of the one [content] applied then. All link
 * conditions come first, then what each link taken fills in, and then the conditions of the entries they lead to. Nothing
 * starts before it is done, so what one entry does can never open another way that was closed, close one that was open or
 * change what another is given.
 *
 * A read can run again, so this changes nothing itself. Why some ways ended waits here until [tell].
 */
internal class WaysOn(
    private val read: ReadAtOnce,
    private val reader: EntryValueReader,
) {
    val content: EngineContent = read.at(AppliedContent)
    private val notes = mutableListOf<(OccurrenceEvidence) -> Unit>()

    /** Records why the ways that ended did, once this is what the chain goes by. */
    fun tell(evidence: OccurrenceEvidence) = notes.forEach { it(evidence) }

    /** The places of the links [step] stores in [field]. */
    fun links(
        step: Values<*>,
        field: ValuePath,
    ): List<ValuePath> = read.items(step, field).map(field::item)

    /** The ways out by [links], without those a creator took away. A link that leads where this content has none fails. */
    fun exits(
        leaving: GoingOn,
        links: Collection<ValuePath>,
    ): List<Exit> =
        links.mapNotNull { at ->
            val place = at.append(LinkFields.to.path)
            val target = (read.value(leaving, place) as Ref<*, *>?)?.target ?: return@mapNotNull null
            val to = ResourceIdentity<Entry>(target, leaving.resource.path)
            val copy = content.chains?.lead(leaving.resource, place, to) ?: return@mapNotNull Exit(leaving, at, to) { it }
            Exit(leaving, at, copy.to.identity, copy::input)
        }

    /** Those of [exits] whose link has its condition met. */
    fun possible(exits: List<Exit>): List<Exit> =
        exits.whoseConditionIsMet(EvidenceReasons.LINK_CONDITION_NOT_MET) { exit ->
            Condition(exit.leaving, exit.at.append(LinkFields.condition.path), exit.to.resource, exit.link)
        }

    /**
     * The entries behind [exits], for whom they start and with what. One behind an outlet of a used book is behind the use,
     * and one this content does not hold is not started.
     */
    fun starts(
        exits: List<Exit>,
        isElsewhere: (Arrival) -> Boolean,
    ): NextStarts {
        val repeats = HashMap<Pair<ResourceIdentity<*>, Identity?>, Int>()

        fun List<Arrival>.starts() =
            mapNotNull { arrival ->
                val linked = content.entry(arrival.at)
                if (linked == null) skipped(arrival.at.resource, EvidenceReasons.ENTRY_NOT_PUBLISHED, arrival.subject)
                linked?.let { it to arrival }
            }.map { (linked, arrival) ->
                val context = arrival.context
                val subject = arrival.subject
                val seed = checkNotNull(context.get(ChainSeed::class)) { "A chain rolls from the event it began with." }
                val arrived = linked.id to subject
                val repeat = repeats.getOrDefault(arrived, 0)
                repeats[arrived] = repeat + 1
                val carried = context.forNextStep().with(seed.into(linked.id, repeat))
                Start(TriggeredEvent(linked.id, linked.entry, subject), carried, repeat)
            }
        val (elsewhere, here) = filledIn(exits).throughOutlets().partition(isElsewhere)
        return NextStarts(thoseThatRun(here.starts()), elsewhere.starts())
    }

    /** Those of [starts] whose entry applies to its subject and has its condition met, which is asked on the engine that runs it. */
    fun thoseThatRun(starts: List<Start>): List<Start> =
        starts
            .filter { start ->
                read.at(AppliesTo(start.event.resource, start.event.identity)).also { applies ->
                    if (!applies) skipped(start.event.resource.resource, EvidenceReasons.BOOK_DOES_NOT_APPLY, start.event.identity)
                }
            }.whoseConditionIsMet(EvidenceReasons.CONDITION_NOT_MET) { start ->
                val entry = Triggered(start.event, start.context, reader)
                Condition(entry, TriggerableFields.condition.path, start.event.resource.resource)
            }.filter { start ->
                // Its action has effects outside the realm, so it does not even begin without what its changes need.
                val dropped = read.droppedFor(Triggered(start.event, start.context, reader))
                if (dropped != null) skipped(start.event.resource.resource, EvidenceReasons.THING_DROPPED, start.event.identity)
                dropped == null
            }

    /**
     * Where [exits] arrive, with what each fills in for the entry it leads to. A link that fills in no value for an input
     * that needs one is not followed, and neither is one with a value that cannot be read. A value for an input the entry
     * does not have, such as one it had before, is passed over unread.
     */
    private fun filledIn(exits: List<Exit>): List<Arrival> =
        exits.mapNotNull { exit ->
            val asked = content.chains?.inputs(exit.to).orEmpty()
            val given = LinkedHashMap<String, Result<Any?>>()
            for (cell in links(exit.leaving, exit.at.append(LinkFields.values.path))) {
                val stored = read.result(exit.leaving, cell.append(FilledInputFields.input.path)).getOrNull() as String? ?: continue
                val input = exit.input(stored)
                if (asked.any { it.key == input }) {
                    given[input] = read.result(exit.leaving, cell.append(InputValueFields.value.path))
                }
            }
            val failure = given.values.firstNotNullOfOrNull { it.exceptionOrNull() }
            val isMissing = asked.any { it.isNeeded && given[it.key]?.getOrNull() == null }
            if (failure == null && !isMissing) return@mapNotNull exit.arriving(asked, given.mapValues { it.value.getOrNull() })
            val to = exit.to.resource
            ended(failure, EvidenceReasons.INPUT_NOT_FILLED_IN, to, exit.leaving.subject, exit.link) {
                "A value of the way to ${to.value} failed."
            }
            null
        }

    /**
     * The chain where it arrives by this way with [values] for the [asked] inputs of the entry there. It runs for the
     * `protagonist` filled in there, so for nobody when that is empty, and for whom it left for when the entry has no such
     * input.
     */
    private fun Exit.arriving(
        asked: Collection<DeclaredOutput>,
        values: Map<String, Any?>,
    ): Arrival {
        val subject = leaving.subject
        val filled = leaving.context.arrivingAt(to, values)
        val same = Arrival(to, filled, subject, leaving.isAnother)
        val protagonist = asked.firstOrNull { it.name == PROTAGONIST } ?: return same
        return when (val given = values[protagonist.key]) {
            null -> Arrival(to, filled, subject = null)
            !is Protagonist, subject?.protagonist -> same
            else -> Arrival(to, filled.with(checkNotNull(filled.get(ChainSeed::class)).about(given)), given, isAnother = true)
        }
    }

    /**
     * These, with each arrival at an outlet of a used book replaced by those of the links that the use hangs behind it,
     * as far as these can be followed. The outlet is one step, so whatever leads to it leads to all of them.
     */
    private fun List<Arrival>.throughOutlets(): List<Arrival> =
        flatMap { arrival ->
            val links = content.chains?.behindOutlet(arrival.at) ?: return@flatMap listOf(arrival)
            val path = arrival.at.path.segments
            val around = InstancePath(path.dropLast(1))
            val use = content.entry(ResourceIdentity<Entry>(ResourceId(path.last()), around)) ?: return@flatMap emptyList()
            // The links are of the use, which knows the outlet as something in the book it is in itself.
            val given = arrival.context.filled[arrival.at].orEmpty()
            val context = arrival.context.arrivingAt(ResourceIdentity<Entry>(arrival.at.resource, around), given)
            val step = Triggered(TriggeredEvent(use.id, use.entry, arrival.subject), context, reader)
            val leaving = GoingOn(step, subject = arrival.subject, isAnother = arrival.isAnother)
            val exits =
                links.mapNotNull { link ->
                    link.at?.let { Exit(leaving, ValuePath(segments = it.segments.dropLast(1)), link.to.identity, link::input) }
                }
            filledIn(possible(exits)).throughOutlets()
        }

    /**
     * Those of these whose [condition] is met. The others are recorded with [reason]. One that cannot be read is not met
     * either: that way ends, and the ways beside it go on.
     */
    private fun <T> List<T>.whoseConditionIsMet(
        reason: String,
        condition: (T) -> Condition,
    ): List<T> =
        filter { way ->
            val asked = condition(way)
            val answer = read.result(asked.scope, asked.path)
            val isMet = answer.getOrNull() == true
            if (!isMet) {
                ended(answer.exceptionOrNull(), reason, asked.entry, asked.scope.subject, asked.link) {
                    "The condition of the way to ${asked.entry.value} failed."
                }
            }
            isMet
        }

    /**
     * Notes why a way to [entry] ended: with [reason], after [failure] when there was one, which [told] says more about. A
     * failure on something that was dropped is none, since anybody can drop a thing while a chain is on its way.
     */
    private fun ended(
        failure: Throwable?,
        reason: String,
        entry: ResourceId,
        subject: Identity?,
        link: ValueLocation?,
        told: () -> String,
    ) {
        val isDropped = (failure as? FormulaReadException)?.reason is FormulaFailure.Dropped
        val step = if (failure == null || isDropped) EvidenceStep.Skipped else EvidenceStep.Failed
        val because = if (isDropped) EvidenceReasons.THING_DROPPED else reason
        notes += { evidence ->
            evidence.record(step, because, entry = entry, subject = subject, link = link)
            if (step == EvidenceStep.Failed) log.log(Level.WARNING, told(), failure)
        }
    }

    private fun skipped(
        target: ResourceId,
        why: String,
        subject: Identity?,
    ) {
        notes += { evidence -> evidence.record(EvidenceStep.Skipped, why, entry = target, subject = subject) }
    }

    /** The condition at [path] of [scope], on the way to [entry] and, when it is one of a [link], of that link. */
    private class Condition(
        val scope: Values<*>,
        val path: ValuePath,
        val entry: ResourceId,
        val link: ValueLocation? = null,
    )

    private companion object {
        val log: Logger = Logger.getLogger(EventRuntime::class.java.name)
    }
}

/**
 * The link stored [at] a place in the entry that a chain is [leaving], for whom and with what. It leads [to] an entry or an
 * outlet, in the same copy or through the border of one. What it fills in for one [input] is for the input that this gives.
 */
internal class Exit(
    val leaving: GoingOn,
    val at: ValuePath,
    val to: ResourceIdentity<*>,
    val input: (String) -> String,
) {
    val link: ValueLocation get() = ValueLocation.of(leaving.resource.resource.toSkir(), at)
}

/** A chain about to go on [at] an entry for [subject], or for nobody, with all it carries and what is filled in there. */
internal class Arrival(
    val at: ResourceIdentity<*>,
    val context: Context,
    val subject: Identity?,
    /** Whether the link brings the chain to another player than the one it ran for. */
    val isAnother: Boolean = false,
)

/** An entry about to start, with what it starts with. */
internal class Start(
    val event: TriggeredEvent<*>,
    val context: Context,
    val repeat: Int,
) {
    /** What began the chain this goes on. It is no value of an entry, so a chain keeps it whatever a creator publishes. */
    val root: ChainRoot? get() = context.get(ChainRoot::class)

    /**
     * What two starts in one tick have the same when they are one: the same player [caused][causedBy] the events right
     * before them, and they are equal, where [repeat] counts the earlier ones of one event. Null when each of them runs.
     */
    fun key(
        causedBy: PrincipalId?,
        lineage: Lineage,
    ): Any? = causedBy?.let { listOf(it, event, context.carried, repeat, lineage.publication, lineage.claims) }
}

/** The entries that a chain starts next: those that run [here], and those for a player of another engine, which asks their conditions. */
internal class NextStarts(
    val here: List<Start>,
    val elsewhere: List<Start>,
)
