package com.typewritermc.formula.chain

import com.typewritermc.formula.check.OutputLoss
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.check.PROTAGONIST_SLOT
import com.typewritermc.formula.check.isNullable
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse

/**
 * An output an entry declares, by the [name] a formula reads it under and its [type]. With an [input] it is not what the
 * entry gives but what each link into it fills in, and [input] is what links and formulas remember it by, so a creator can
 * rename it. One that [isKept] is a `let` of its changes, whose type only the check of those says.
 */
data class DeclaredOutput(
    val name: String,
    val type: TypeUse,
    val input: String? = null,
    val isKept: Boolean = false,
) {
    /** What stays the same whatever the output is called. */
    val key: String get() = input ?: name

    /** Whether every link into the entry has to fill it in. */
    val isNeeded: Boolean get() = input != null && !mayBeNull

    /** Whether it can be there without a value, which it then gives as null. */
    val mayBeNull: Boolean get() = type.isNullable

    companion object {
        /** A `let` called [name]. */
        fun kept(name: String) = DeclaredOutput(name, ScalarKind.UNIT.use, isKept = true)
    }
}

/**
 * A link from [source] to [target] that sits in the [field] of [source], which decides what following it supplies. It is
 * null for a link only [target] stores, which supplies nothing.
 */
data class ChainLink(
    val source: ResourceIdentity<*>,
    val field: String?,
    val target: ResourceIdentity<*>,
)

/** An [output] as [producer] gives it. Equal outputs of two producers are two of these. */
data class ProducedOutput(
    val producer: ResourceIdentity<*>,
    val output: DeclaredOutput,
)

/** How sure a chain is to carry an output it can carry. */
enum class Presence {
    /** Every way to get here gives it. */
    Always,

    /** Only some ways do, so reading it is a problem. */
    Sometimes,
}

/**
 * Where one value of a chain can be from at one place, whether some way here leaves its name [open] to it, and what changes on
 * the ways here did to it.
 */
internal data class Carried(
    val origins: Set<ValueOrigin>,
    val open: Boolean,
    val loss: OutputLoss? = null,
) {
    /** What is known where a chain can come with this or with [other]. It is only gone for certain when it is gone on both. */
    fun or(other: Carried): Carried {
        val both = listOf(this, other).filter { ValueOrigin.Producer in it.origins }
        val by = both.flatMapTo(hashSetOf()) { it.loss?.by.orEmpty() }
        val loss = if (by.isEmpty()) null else OutputLoss(by, both.all { it.loss?.certain == true })
        return Carried(origins + other.origins, open || other.open, loss)
    }

    /** This after changes of [by] dropped it, [always] or only perhaps. */
    fun droppedBy(
        by: ResourceId,
        always: Boolean,
    ): Carried =
        when {
            always -> copy(loss = OutputLoss(setOf(by), certain = true))
            loss?.certain == true -> this
            else -> copy(loss = OutputLoss(loss?.by.orEmpty() + by, certain = false))
        }
}

/**
 * The outputs a chain can carry at one place. One it can never carry there is not among them. The input of an entry covers
 * every earlier output of its name, which is then read only under its own entry.
 */
@ConsistentCopyVisibility
data class AvailableOutputs internal constructor(
    private val carried: Map<ProducedOutput, Carried>,
) {
    val all: Map<ProducedOutput, Presence> by lazy {
        carried.filterValues { ValueOrigin.Producer in it.origins }.mapValues { (_, it) ->
            if (ValueOrigin.Nowhere in it.origins) Presence.Sometimes else Presence.Always
        }
    }

    /** What [producer] gives here. */
    fun of(producer: ResourceIdentity<*>): Map<DeclaredOutput, Presence> =
        all.filterKeys { it.producer == producer }.mapKeys { (produced, _) -> produced.output }

    /** Every output the bare [name] can mean. With more than one it is ambiguous and has to name its producer. */
    fun named(name: String): Map<ProducedOutput, Presence> = all.filterKeys { it.output.name == name && !isCovered(it) }

    /** Whether the bare name of [output] always means a later input. */
    fun isCovered(output: ProducedOutput): Boolean = carried[output]?.open != true

    /** What changes on the ways here dropped of [output]. */
    fun lossOf(output: ProducedOutput): OutputLoss? = carried[output]?.loss

    /** Every origin [output] can have here, none when no way here is known yet. */
    internal fun originsOf(output: ProducedOutput): Set<ValueOrigin> = (carried[output] ?: ABSENT).origins

    /**
     * What is available once [producer] supplied [outputs], which replace all it gave before: along one of its links, or for
     * its own changes after its action. What a link filled in for it stays. Whoever gives a `protagonist` says for whom the
     * chain runs from there, so that name then means nobody who came before.
     */
    fun producing(
        producer: ResourceIdentity<*>,
        outputs: Set<DeclaredOutput>,
    ): AvailableOutputs {
        val before = carried.filterKeys { it.producer != producer || it.output.input != null }
        val covered = if (outputs.any { it.name == PROTAGONIST_SLOT }) before.covering(setOf(PROTAGONIST_SLOT)) else before
        return AvailableOutputs(covered + outputs.givenBy(producer))
    }

    /** What is available once the changes of [entry] [dropped] some of it, true for what they always drop. */
    fun losing(
        entry: ResourceIdentity<*>,
        dropped: Map<OutputName, Boolean>,
    ): AvailableOutputs {
        if (dropped.isEmpty()) return this
        return AvailableOutputs(
            carried.mapValues { (produced, it) ->
                val producer = produced.producer
                val names = listOf(produced.output.key, produced.output.name).map { OutputName(producer.resource, it) }
                val always = names.firstNotNullOfOrNull(dropped::get)
                if (always == null || producer.path != entry.path) it else it.droppedBy(entry.resource, always)
            },
        )
    }

    /** What is available on arrival at [entry], whose link filled in its [inputs] in place of those of an earlier visit. */
    fun arrivingAt(
        entry: ResourceIdentity<*>,
        inputs: Set<DeclaredOutput>,
    ): AvailableOutputs {
        val names = inputs.mapTo(hashSetOf()) { it.name }
        val before = carried.filterKeys { it.producer != entry || it.output.input == null }
        return AvailableOutputs(before.covering(names) + inputs.givenBy(entry))
    }

    /** What is available where a chain can come either way. */
    internal fun or(other: AvailableOutputs) =
        AvailableOutputs(
            (carried.keys + other.carried.keys).associateWith { (carried[it] ?: ABSENT).or(other.carried[it] ?: ABSENT) },
        )

    /** What is available when [output] comes from [origin] here, whatever brought it before. */
    internal fun having(
        output: ProducedOutput,
        origin: ValueOrigin,
    ) = AvailableOutputs(carried + (output to Carried(setOf(origin), open = true)))

    internal companion object {
        private val ABSENT = Carried(setOf(ValueOrigin.Nowhere), open = false)

        /** What a chain carries where it begins. */
        val NONE = AvailableOutputs(emptyMap())

        /** Where chains only go round so far, nothing says yet that a way there lacks any of [outputs]. */
        fun unknown(outputs: Collection<ProducedOutput>) = AvailableOutputs(outputs.associateWith { Carried(emptySet(), open = false) })
    }
}

/** These once each of [names] means something later. */
private fun Map<ProducedOutput, Carried>.covering(names: Set<String>): Map<ProducedOutput, Carried> =
    mapValues { (produced, it) -> if (produced.output.name in names) it.copy(open = false) else it }

private fun Set<DeclaredOutput>.givenBy(producer: ResourceIdentity<*>) =
    associate { ProducedOutput(producer, it) to Carried(setOf(ValueOrigin.Producer), open = true) }

/**
 * The ways a chain can take: from what it has at each of its [beginnings], along the links of [gives], each with what
 * following it supplies, and [loses] what the changes before following it dropped. [inputsOf] says what every link into an
 * entry fills in.
 */
internal class ChainWays(
    val beginnings: Map<ResourceIdentity<*>, AvailableOutputs>,
    val gives: Map<ChainLink, Set<DeclaredOutput>>,
    private val loses: Map<ChainLink, Map<OutputName, Boolean>>,
    private val inputsOf: (ResourceIdentity<*>) -> Set<DeclaredOutput>,
) {
    /** These ways as they bring [output] alone. */
    fun of(output: ProducedOutput): ChainWays {
        fun Set<DeclaredOutput>.wanted(giver: ResourceIdentity<*>) = filterTo(linkedSetOf()) { ProducedOutput(giver, it) == output }
        return ChainWays(
            beginnings.mapValues { (_, there) ->
                val origins = there.originsOf(output)
                AvailableOutputs(mapOf(output to Carried(origins, open = false)))
            },
            gives.mapValues { (link, given) -> given.wanted(link.source) },
            loses,
        ) { inputsOf(it).wanted(it) }
    }

    /**
     * What a chain can carry on arrival at each entry it gets to, where [joined] says what an entry makes of what arrives. A
     * loop is followed until nothing changes: each pass can only find more origins, so it ends, and the first visit always
     * counts.
     */
    fun arrivals(
        joined: (ResourceIdentity<*>, AvailableOutputs) -> AvailableOutputs = { _, it -> it },
    ): Map<ResourceIdentity<*>, AvailableOutputs> {
        val outgoing = gives.keys.groupBy { it.source }
        val arrivals = beginnings.mapValuesTo(HashMap()) { (entry, there) -> joined(entry, there) }
        val pending = LinkedHashSet(beginnings.keys)
        while (pending.isNotEmpty()) {
            val source = pending.first()
            pending -= source
            outgoing[source].orEmpty().forEach { link ->
                val arriving = joined(link.target, along(link, arrivals.getValue(source)).arrivingAt(link.target, inputsOf(link.target)))
                val before = arrivals[link.target]
                val after = before?.or(arriving) ?: arriving
                if (after != before) {
                    arrivals[link.target] = after
                    pending += link.target
                }
            }
        }
        return arrivals
    }

    /** What a chain that has [there] at the source of [link] carries along it. */
    fun along(
        link: ChainLink,
        there: AvailableOutputs,
    ): AvailableOutputs = there.producing(link.source, gives.getValue(link)).losing(link.source, loses[link].orEmpty())
}

/**
 * What a chain can carry on arrival at each entry of a sequence, worked out from its links alone: those it can follow from
 * where it begins, and what following each gives.
 */
class ChainOutputs private constructor(
    private val ways: ChainWays,
    private val arrivals: Map<ResourceIdentity<*>, AvailableOutputs>,
) {
    /** What the condition and action inputs of [entry] can read, or null when no chain gets there and it asks for nothing. */
    fun at(entry: ResourceIdentity<*>): AvailableOutputs? = arrivals[entry]

    /** How [reader] can have [output] for certain when only some ways bring it. An entry that is [asking] for it already stays as it is. */
    fun joining(
        output: ProducedOutput,
        reader: ResourceIdentity<*>,
        asking: (ResourceIdentity<*>) -> Boolean = { false },
    ): JoinedInputs = ways.of(output).joinedFor(output, reader, asking)

    companion object {
        /**
         * Follows every way a chain can take through [links] from [starts], those of [entries] a chain can begin at. An entry
         * that can be linked to and also begin a chain belongs there too, since it then has nothing before it. [inputsOf]
         * says what every link into that entry fills in, and [outputsOf] what following a link in that field of that entry
         * supplies. [droppedOf] says what the changes made before that dropped.
         *
         * A link whose source no chain reaches counts for nothing. Where nothing starts a chain yet, an entry can still read
         * the inputs that whatever will start it has to fill in, so a creator can write the end of a chain first.
         */
        fun analyse(
            entries: Collection<ResourceIdentity<*>>,
            starts: Set<ResourceIdentity<*>>,
            links: Collection<ChainLink>,
            inputsOf: (ResourceIdentity<*>) -> Set<DeclaredOutput>,
            droppedOf: (source: ResourceIdentity<*>, field: String) -> Map<OutputName, Boolean> = { _, _ -> emptyMap() },
            outputsOf: (source: ResourceIdentity<*>, field: String) -> Set<DeclaredOutput>,
        ): ChainOutputs {
            val reached = starts.leadingAlong(links.groupBy({ it.source }, { it.target }))
            val waiting = links.filter { it.source !in reached && it.target !in reached }
            val unstarted =
                entries.filterNot { it in reached }.firstGroups(waiting).flatMap { group ->
                    val asked = group.flatMap { entry -> inputsOf(entry).map { ProducedOutput(entry, it) } }
                    group.map { it to AvailableOutputs.unknown(asked).arrivingAt(it, inputsOf(it)) }
                }
            val given =
                links.filter { it.source in reached }.associateWith { link ->
                    link.field?.let { outputsOf(link.source, it) }.orEmpty()
                }
            val ways =
                ChainWays(
                    starts.associateWith { AvailableOutputs.NONE.arrivingAt(it, inputsOf(it)) } + unstarted,
                    given + waiting.associateWith { emptySet() },
                    links.associateWith { link -> link.field?.let { droppedOf(link.source, it) }.orEmpty() },
                    inputsOf,
                )
            return ChainOutputs(ways, ways.arrivals().filter { (entry, there) -> entry in reached || there.all.isNotEmpty() })
        }

        /**
         * The groups of entries a chain through these can only begin in: those of a group all lead to each other, most often
         * because it has only one, and no other of the [links] leads into it.
         */
        private fun List<ResourceIdentity<*>>.firstGroups(links: List<ChainLink>): List<Set<ResourceIdentity<*>>> {
            val onward = links.groupBy({ it.source }, { it.target })
            val back = links.groupBy({ it.target }, { it.source })
            val behind = hashSetOf<ResourceIdentity<*>>()
            return mapNotNull { entry ->
                if (entry in behind) null else entry.firstGroup(onward, back).also { behind += it.leadingAlong(onward) }
            }
        }

        private tailrec fun ResourceIdentity<*>.firstGroup(
            onward: Map<ResourceIdentity<*>, List<ResourceIdentity<*>>>,
            back: Map<ResourceIdentity<*>, List<ResourceIdentity<*>>>,
        ): Set<ResourceIdentity<*>> {
            val before = setOf(this).leadingAlong(back)
            val after = setOf(this).leadingAlong(onward)
            val further = before.lastOrNull { it !in after } ?: return before
            return further.firstGroup(onward, back)
        }
    }
}

/** These and every entry they lead to along [next], the furthest last. */
internal fun Set<ResourceIdentity<*>>.leadingAlong(next: Map<ResourceIdentity<*>, List<ResourceIdentity<*>>>): Set<ResourceIdentity<*>> {
    val found = LinkedHashSet(this)
    val pending = ArrayDeque(this)
    while (pending.isNotEmpty()) next[pending.removeFirst()].orEmpty().forEach { if (found.add(it)) pending += it }
    return found
}
