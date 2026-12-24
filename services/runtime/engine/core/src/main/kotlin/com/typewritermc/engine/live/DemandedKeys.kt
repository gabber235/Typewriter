package com.typewritermc.engine.live

import com.typewritermc.engine.values.Arrivals
import com.typewritermc.engine.values.EngineState
import com.typewritermc.identity.Identity
import com.typewritermc.live.LiveKey
import com.typewritermc.live.LiveShape
import kotlin.reflect.KClass

/**
 * The live values something reads, by type and by each identity they name, so an event about one player finds that
 * player's values without looking at anyone else's.
 */
internal class DemandedKeys {
    private val byType = HashMap<String, LinkedHashSet<LiveKey<*>>>()
    private val byIdentity = HashMap<Pair<String, Identity>, LinkedHashSet<LiveKey<*>>>()

    /** Keys that may have no value: those demanded since the last look, and those that had no answer then. */
    private var unwritten = linkedSetOf<LiveKey<*>>()

    /** Who was here at the last look. Whoever came since has no values. */
    private var seen: Arrivals? = null

    @Synchronized
    fun changed(
        gained: Collection<LiveKey<*>>,
        lost: Collection<LiveKey<*>>,
    ) {
        lost.forEach { key ->
            byType.drop(key.declaration, key)
            key.identities.values.forEach { byIdentity.drop(key.declaration to it, key) }
        }
        gained.forEach { key ->
            byType.getOrPut(key.declaration) { linkedSetOf() } += key
            key.identities.values.forEach { byIdentity.getOrPut(key.declaration to it) { linkedSetOf() } += key }
        }
        unwritten -= lost.toSet()
        unwritten += gained
    }

    @Synchronized
    fun any(declaration: String): Boolean = declaration in byType

    @Synchronized
    fun of(declaration: String): List<LiveKey<*>> = byType[declaration]?.toList().orEmpty()

    /** The keys of [shape]'s type an event about [identities] can say something of: all, when it names no key. */
    @Synchronized
    fun about(
        shape: LiveShape<*>,
        identities: Set<Identity>,
    ): List<LiveKey<*>> {
        val kinds = shape.inputs.mapTo(linkedSetOf()) { it.type.classifier as KClass<*> }
        return kinds
            .map { kind -> identities.filter(kind::isInstance) }
            .filter { it.isNotEmpty() }
            .map { named -> named.flatMapTo(linkedSetOf()) { byIdentity[shape.declaration to it].orEmpty() } }
            .minByOrNull { it.size }
            .let { it ?: byType[shape.declaration].orEmpty() }
            .toList()
    }

    /** The keys about someone here that have no value in [state]. */
    @Synchronized
    fun unwritten(state: EngineState): List<LiveKey<*>> {
        val due = if (seen === state.arrivals) unwritten else byType.values.flatten()
        seen = state.arrivals
        unwritten = due.filterTo(linkedSetOf()) { it !in state.live && state.arrivals.holds(it) }
        return unwritten.toList()
    }

    private fun <K> MutableMap<K, LinkedHashSet<LiveKey<*>>>.drop(
        index: K,
        key: LiveKey<*>,
    ) {
        val keys = this[index] ?: return
        keys -= key
        if (keys.isEmpty()) remove(index)
    }
}
