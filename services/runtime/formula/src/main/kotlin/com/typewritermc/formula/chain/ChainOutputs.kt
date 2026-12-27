package com.typewritermc.formula.chain

import com.typewritermc.formula.check.isNullable
import com.typewritermc.identity.ResourceIdentity
import skirout.editor.v1.type_catalog.TypeUse

/**
 * An output an entry declares, by the [name] a formula reads it under and its [type]. With an [input] it is not what the
 * entry gives but what each link into it fills in, and [input] is what links and formulas remember it by, so a creator can
 * rename it.
 */
data class DeclaredOutput(
    val name: String,
    val type: TypeUse,
    val input: String? = null,
) {
    /** What stays the same whatever the output is called. */
    val key: String get() = input ?: name

    /** Whether every link into the entry has to fill it in. */
    val isNeeded: Boolean get() = input != null && !mayBeNull

    /** Whether it can be there without a value, which it then gives as null. */
    val mayBeNull: Boolean get() = type.isNullable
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
 * The outputs a chain can carry at one place. One it can never carry there is not among them. The input of an entry covers
 * every earlier output of its name, which is then read only under its own entry. The [open] ones are those that some way
 * here leaves uncovered.
 */
@ConsistentCopyVisibility
data class AvailableOutputs internal constructor(
    private val possible: Set<ProducedOutput>,
    private val guaranteed: Set<ProducedOutput>,
    private val open: Set<ProducedOutput>,
) {
    val all: Map<ProducedOutput, Presence> get() = possible.associateWith(::presence)

    /** What [producer] gives here. */
    fun of(producer: ResourceIdentity<*>): Map<DeclaredOutput, Presence> =
        possible.filter { it.producer == producer }.associate { it.output to presence(it) }

    /** Every output the bare [name] can mean. With more than one it is ambiguous and has to name its producer. */
    fun named(name: String): Map<ProducedOutput, Presence> = open.filter { it.output.name == name }.associateWith(::presence)

    /** Whether the bare name of [output] always means a later input. */
    fun isCovered(output: ProducedOutput): Boolean = output !in open

    /**
     * What is available once [producer] supplied [outputs], which replace all it gave before: along one of its links, or for
     * its own changes after its action. What a link filled in for it stays.
     */
    fun producing(
        producer: ResourceIdentity<*>,
        outputs: Set<DeclaredOutput>,
    ): AvailableOutputs {
        val given = outputs.map { ProducedOutput(producer, it) }

        fun Set<ProducedOutput>.replaced() = filterNot { it.producer == producer && it.output.input == null }.toSet() + given
        return AvailableOutputs(possible.replaced(), guaranteed.replaced(), open.replaced())
    }

    /** What is available on arrival at [entry], whose link filled in its [inputs] in place of those of an earlier visit. */
    fun arrivingAt(
        entry: ResourceIdentity<*>,
        inputs: Set<DeclaredOutput>,
    ): AvailableOutputs {
        val names = inputs.mapTo(hashSetOf()) { it.name }
        val filled = inputs.map { ProducedOutput(entry, it) }

        fun Set<ProducedOutput>.refilled() = filterNot { it.producer == entry && it.output.input != null }.toSet() + filled
        val uncovered = open.filterNot { it.output.name in names }.toSet()
        return AvailableOutputs(possible.refilled(), guaranteed.refilled(), uncovered.refilled())
    }

    /** What is available where a chain can come either way. */
    internal fun or(other: AvailableOutputs) =
        AvailableOutputs(possible + other.possible, guaranteed intersect other.guaranteed, open + other.open)

    private fun presence(output: ProducedOutput) = if (output in guaranteed) Presence.Always else Presence.Sometimes

    internal companion object {
        /** What a chain carries where it begins. */
        val NONE = AvailableOutputs(emptySet(), emptySet(), emptySet())
    }
}

/**
 * What a chain can carry on [arrivals] at each entry of a sequence, worked out from its links alone: those it can follow
 * from where it [begins], and what following each [gives].
 */
class ChainOutputs private constructor(
    private val arrivals: Map<ResourceIdentity<*>, AvailableOutputs>,
    private val begins: Set<ResourceIdentity<*>>,
    private val gives: Map<ChainLink, Set<DeclaredOutput>>,
) {
    /** What the condition and action inputs of [entry] can read, or null when no chain gets there and it asks for nothing. */
    fun at(entry: ResourceIdentity<*>): AvailableOutputs? = arrivals[entry]

    /** How [reader] can have [output] for certain when only some ways bring it. An entry that is [asking] for it already stays as it is. */
    fun joining(
        output: ProducedOutput,
        reader: ResourceIdentity<*>,
        asking: (ResourceIdentity<*>) -> Boolean = { false },
    ): JoinedInputs {
        val isInput = output.output.input != null
        return WaysOf(output.producer, isInput, begins, gives.keys) { output.output in gives.getValue(it) }.joinedFor(reader, asking)
    }

    companion object {
        /**
         * Follows every way a chain can take through [links] from [starts], those of [entries] a chain can begin at. An entry
         * that can be linked to and also begin a chain belongs there too, since it then has nothing before it. [inputsOf]
         * says what every link into that entry fills in, and [outputsOf] what following a link in that field of that entry
         * supplies.
         *
         * A link whose source no chain reaches counts for nothing. Where nothing starts a chain yet, an entry can still read
         * the inputs that whatever will start it has to fill in, so a creator can write the end of a chain first.
         */
        fun analyse(
            entries: Collection<ResourceIdentity<*>>,
            starts: Set<ResourceIdentity<*>>,
            links: Collection<ChainLink>,
            inputsOf: (ResourceIdentity<*>) -> Set<DeclaredOutput>,
            outputsOf: (source: ResourceIdentity<*>, field: String) -> Set<DeclaredOutput>,
        ): ChainOutputs {
            val given = links.toSet().associateWith { link -> link.field?.let { outputsOf(link.source, it) }.orEmpty() }
            val reached = follow(starts.associateWith { AvailableOutputs.NONE }, given, inputsOf)
            val waiting = given.keys.filter { it.source !in reached && it.target !in reached }.associateWith { emptySet<DeclaredOutput>() }
            val led = waiting.keys.mapTo(hashSetOf()) { it.target }
            val unstarted = HashMap<ResourceIdentity<*>, AvailableOutputs>()
            val begins = starts.toMutableSet()
            // Those nothing leads to first, and then whichever is left: a loop that nothing leads into.
            entries.filter { it !in reached }.sortedBy { it in led }.forEach { entry ->
                if (entry in unstarted) return@forEach
                begins += entry
                val from = mapOf(entry to AvailableOutputs.NONE.arrivingAt(entry, inputsOf(entry)))
                follow(from, waiting, inputsOf).forEach { (at, carried) -> unstarted.merge(at, carried, AvailableOutputs::or) }
            }
            val followed = given.filterKeys { it.source in reached } + waiting
            return ChainOutputs(unstarted.filterValues { it.all.isNotEmpty() } + reached, begins, followed)
        }

        /**
         * What arrives at each entry the links of [gives] lead to from what is there at the start. A loop is followed until nothing
         * changes: each pass can only find more outputs that are possible and fewer that are certain, so it ends, and the
         * first visit always counts.
         */
        private fun follow(
            from: Map<ResourceIdentity<*>, AvailableOutputs>,
            gives: Map<ChainLink, Set<DeclaredOutput>>,
            inputsOf: (ResourceIdentity<*>) -> Set<DeclaredOutput>,
        ): Map<ResourceIdentity<*>, AvailableOutputs> {
            val outgoing = gives.entries.groupBy { (link, _) -> link.source }
            val arrivals = HashMap(from)
            val pending = LinkedHashSet(from.keys)
            while (pending.isNotEmpty()) {
                val source = pending.first()
                pending -= source
                val carried = arrivals.getValue(source)
                outgoing[source].orEmpty().forEach { (link, given) ->
                    val arriving = carried.producing(source, given).arrivingAt(link.target, inputsOf(link.target))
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
    }
}
