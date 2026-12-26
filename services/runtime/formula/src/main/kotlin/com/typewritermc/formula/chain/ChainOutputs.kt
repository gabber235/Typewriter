package com.typewritermc.formula.chain

import com.typewritermc.identity.ResourceIdentity
import skirout.editor.v1.type_catalog.TypeUse

/** An output an entry declares, by the [name] a formula reads it under and its [type]. */
data class DeclaredOutput(
    val name: String,
    val type: TypeUse,
)

/** What firing the links of one field supplies: always the [guaranteed] outputs, and any of the [optional] ones. */
data class LinkOutputs(
    val guaranteed: Set<DeclaredOutput> = emptySet(),
    val optional: Set<DeclaredOutput> = emptySet(),
) {
    companion object {
        val NONE: LinkOutputs = LinkOutputs()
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

    /** Only some ways do, so it reads as nullable. */
    Sometimes,
}

/** The outputs a chain can carry at one place. One it can never carry there is not among them. */
@ConsistentCopyVisibility
data class AvailableOutputs internal constructor(
    private val possible: Set<ProducedOutput>,
    private val guaranteed: Set<ProducedOutput>,
) {
    val all: Map<ProducedOutput, Presence> get() = possible.associateWith(::presence)

    /** What [producer] gives here. */
    fun of(producer: ResourceIdentity<*>): Map<DeclaredOutput, Presence> =
        possible.filter { it.producer == producer }.associate { it.output to presence(it) }

    /** Every output called [name]. With more than one, the bare name is ambiguous and has to name its producer. */
    fun named(name: String): Map<ProducedOutput, Presence> = possible.filter { it.output.name == name }.associateWith(::presence)

    /**
     * What is available once [producer] supplied [outputs], which replace all it gave before: along one of its links, or for
     * its own changes after its action.
     */
    fun producing(
        producer: ResourceIdentity<*>,
        outputs: LinkOutputs,
    ): AvailableOutputs {
        fun Set<ProducedOutput>.replacedBy(given: Set<DeclaredOutput>) =
            filterNot { it.producer == producer }.toSet() + given.map { ProducedOutput(producer, it) }
        return AvailableOutputs(
            possible.replacedBy(outputs.guaranteed + outputs.optional),
            guaranteed.replacedBy(outputs.guaranteed),
        )
    }

    /** What is available where a chain can come either way. */
    internal fun or(other: AvailableOutputs) = AvailableOutputs(possible + other.possible, guaranteed intersect other.guaranteed)

    private fun presence(output: ProducedOutput) = if (output in guaranteed) Presence.Always else Presence.Sometimes

    internal companion object {
        /** What a chain carries where it begins. */
        val NONE = AvailableOutputs(emptySet(), emptySet())
    }
}

/** What a chain can carry on arrival at each entry of a sequence, worked out from its links alone. */
class ChainOutputs private constructor(
    private val arrivals: Map<ResourceIdentity<*>, AvailableOutputs>,
) {
    /** What the conditions and action inputs of [entry] can read, or null when no chain gets there. */
    fun at(entry: ResourceIdentity<*>): AvailableOutputs? = arrivals[entry]

    companion object {
        /**
         * Follows every way a chain can take through [links] from [starts], the entries a chain can begin at. An entry that
         * can be linked to and also begin a chain belongs there too, since it then has nothing before it. [outputsOf] says
         * what following a link in that field of that entry supplies.
         *
         * A link whose source no chain reaches counts for nothing. A loop is followed until nothing changes: each pass can
         * only find more outputs that are possible and fewer that are certain, so it ends, and the first visit always counts.
         */
        fun analyse(
            starts: Set<ResourceIdentity<*>>,
            links: Collection<ChainLink>,
            outputsOf: (source: ResourceIdentity<*>, field: String) -> LinkOutputs,
        ): ChainOutputs {
            val outgoing = links.groupBy(ChainLink::source)
            val arrivals = HashMap<ResourceIdentity<*>, AvailableOutputs>()
            starts.associateWithTo(arrivals) { AvailableOutputs.NONE }
            val pending = LinkedHashSet(starts)
            while (pending.isNotEmpty()) {
                val source = pending.first()
                pending -= source
                val carried = arrivals.getValue(source)
                outgoing[source].orEmpty().forEach { link ->
                    val supplied = link.field?.let { outputsOf(source, it) } ?: LinkOutputs.NONE
                    val arriving = carried.producing(source, supplied)
                    val before = arrivals[link.target]
                    val after = before?.or(arriving) ?: arriving
                    if (after != before) {
                        arrivals[link.target] = after
                        pending += link.target
                    }
                }
            }
            return ChainOutputs(arrivals)
        }
    }
}
