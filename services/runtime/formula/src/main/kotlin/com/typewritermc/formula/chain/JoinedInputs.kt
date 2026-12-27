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
 * The ways chains take along [links] from [starts], as they bring one value of [producer]. [gives] says which links of the
 * producer give it on. With [isInput] it is an input of the producer, which is there from its arrival on.
 */
internal class WaysOf(
    private val producer: ResourceIdentity<*>,
    private val isInput: Boolean,
    private val starts: Set<ResourceIdentity<*>>,
    links: Collection<ChainLink>,
    private val gives: (ChainLink) -> Boolean,
) {
    private val into = links.toSet().groupBy { it.target }

    /** How [reader] gets the value for certain. An entry that is [asking] for it already is used as it is. */
    fun joinedFor(
        reader: ResourceIdentity<*>,
        asking: (ResourceIdentity<*>) -> Boolean = { false },
    ): JoinedInputs {
        val origins = joinedOrigins()
        val origin = origins[reader]?.single() ?: ValueOrigin.Nowhere
        val asked = linkedMapOf<ResourceIdentity<*>, Map<ChainLink, ValueOrigin>>()
        val pending = ArrayDeque(listOf(origin))
        while (pending.isNotEmpty()) {
            val entry = (pending.removeFirst() as? ValueOrigin.Input)?.entry ?: continue
            if (entry in asked) continue
            val open = if (asking(entry)) emptyList() else into.getValue(entry)
            val filled = open.associateWith { along(it, origins) }.filterValues { it.isNotEmpty() }.mapValues { it.value.single() }
            asked[entry] = filled
            pending += filled.values
        }
        return JoinedInputs(origin, asked)
    }

    /**
     * The one origin the value has at each entry once every entry where ways with different ones come together has an input.
     *
     * An input only where the value is read is not enough: the links there could then have it only sometimes themselves.
     */
    private fun joinedOrigins(): Map<ResourceIdentity<*>, Set<ValueOrigin>> {
        val joins = mutableSetOf<ResourceIdentity<*>>()
        while (true) {
            val origins = origins(joins)
            val more = into.keys.filter { it !in joins && !isFixed(it) && waysInto(it, origins).size > 1 }
            if (more.isEmpty()) return origins
            joins += more
        }
    }

    private fun isFixed(entry: ResourceIdentity<*>) = isInput && entry == producer

    /** Every origin the value can have on arrival at each entry a chain gets to, where each of [joins] has its own input. */
    private fun origins(joins: Set<ResourceIdentity<*>>): Map<ResourceIdentity<*>, Set<ValueOrigin>> {
        val found = HashMap<ResourceIdentity<*>, Set<ValueOrigin>>()
        val out = into.values.flatten().groupBy { it.source }

        fun arriving(
            entry: ResourceIdentity<*>,
            ways: Set<ValueOrigin>,
        ) = when {
            isFixed(entry) -> setOf(ValueOrigin.Producer)
            entry in joins -> setOf(ValueOrigin.Input(entry))
            else -> ways
        }
        starts.forEach { found[it] = arriving(it, setOf(ValueOrigin.Nowhere)) }
        val pending = LinkedHashSet(starts)
        while (pending.isNotEmpty()) {
            val source = pending.first()
            pending -= source
            out[source].orEmpty().forEach { link ->
                val before = found[link.target]
                val after = before.orEmpty() + arriving(link.target, along(link, found))
                if (after != before) {
                    found[link.target] = after
                    pending += link.target
                }
            }
        }
        return found
    }

    /** The different sets of origins the ways into [entry] have. A chain that begins there has nothing before it. */
    private fun waysInto(
        entry: ResourceIdentity<*>,
        origins: Map<ResourceIdentity<*>, Set<ValueOrigin>>,
    ): Set<Set<ValueOrigin>> {
        val ways = into.getValue(entry).mapTo(hashSetOf()) { along(it, origins) }
        if (entry in starts) ways += setOf<ValueOrigin>(ValueOrigin.Nowhere)
        return ways - setOf(emptySet())
    }

    private fun along(
        link: ChainLink,
        origins: Map<ResourceIdentity<*>, Set<ValueOrigin>>,
    ): Set<ValueOrigin> {
        val arrived = origins[link.source].orEmpty()
        if (arrived.isEmpty() || isInput || link.source != producer) return arrived
        return setOf(if (gives(link)) ValueOrigin.Producer else ValueOrigin.Nowhere)
    }
}
