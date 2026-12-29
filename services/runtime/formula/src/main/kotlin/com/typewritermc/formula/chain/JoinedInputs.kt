package com.typewritermc.formula.chain

import com.typewritermc.identity.ResourceIdentity

/** Where an entry has one value of a chain from. */
sealed interface ValueOrigin {
    /** The entry that gives the value, whichever way brings it here. */
    data object Producer : ValueOrigin

    /** The input the value goes on as, which every link into [entry] fills in. */
    data class Input(
        val entry: ResourceIdentity<*>,
    ) : ValueOrigin

    /** Nothing: the way here did not bring it. */
    data object Nowhere : ValueOrigin
}

/**
 * How an entry gets a value for certain that only some ways bring: from [origin], once each entry of [asked] has an input
 * for it. Those are the entries where ways come together that have it from different origins. Each link into one fills the
 * input in from the origin given for it, and a link that has it from nowhere waits for a creator.
 */
data class JoinedInputs(
    val origin: ValueOrigin,
    val asked: Map<ResourceIdentity<*>, Map<ChainLink, ValueOrigin>>,
)

/**
 * How [reader] gets [output] for certain, where these are the ways as they bring it. An entry that is [asking] for it already
 * is used as it is.
 */
internal fun ChainWays.joinedFor(
    output: ProducedOutput,
    reader: ResourceIdentity<*>,
    asking: (ResourceIdentity<*>) -> Boolean,
): JoinedInputs {
    val into = gives.keys.groupBy { it.target }
    val arrivals = joinedArrivals(output, into)

    fun originAlong(link: ChainLink) = arrivals[link.source]?.let { along(link, it).originsOf(output).singleOrNull() }

    val origin = arrivals[reader]?.originsOf(output)?.singleOrNull() ?: ValueOrigin.Nowhere
    val asked = linkedMapOf<ResourceIdentity<*>, Map<ChainLink, ValueOrigin>>()
    val pending = ArrayDeque(listOf(origin))
    while (pending.isNotEmpty()) {
        val entry = (pending.removeFirst() as? ValueOrigin.Input)?.entry ?: continue
        if (entry in asked) continue
        val open = if (asking(entry)) emptyList() else into.getValue(entry)
        val filled = open.mapNotNull { link -> originAlong(link)?.let { link to it } }.toMap()
        asked[entry] = filled
        pending += filled.values
    }
    return JoinedInputs(origin, asked)
}

/**
 * What arrives at each entry once every entry where ways with different origins of [output] come together has an input for it.
 *
 * An input only where the value is read is not enough: the links there could then have it only sometimes themselves.
 */
private fun ChainWays.joinedArrivals(
    output: ProducedOutput,
    into: Map<ResourceIdentity<*>, List<ChainLink>>,
): Map<ResourceIdentity<*>, AvailableOutputs> {
    val joins = mutableSetOf<ResourceIdentity<*>>()
    // The links into the producer fill in an input of its own already.
    val open = if (output.output.input == null) into else into - output.producer
    while (true) {
        val arrivals = arrivals { entry, arriving -> if (entry in joins) arriving.having(output, ValueOrigin.Input(entry)) else arriving }
        val more =
            open.filterKeys { it !in joins }.filterValues { links ->
                val ways = links.mapNotNull { link -> arrivals[link.source]?.let { along(link, it).originsOf(output) } }
                (ways + listOfNotNull(beginnings[links.first().target]?.originsOf(output))).filter { it.isNotEmpty() }.toSet().size > 1
            }
        if (more.isEmpty()) return arrivals
        joins += more.keys
    }
}
