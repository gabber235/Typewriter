package com.typewritermc.events

import java.util.Collections
import java.util.IdentityHashMap
import kotlin.reflect.KClass

/** One deployment's part instances, constructor resolution and lifetime, shared by every host. */
class EngineParts(
    providers: List<EnginePartProvider>,
    private val external: (KClass<*>) -> Any? = { null },
) : EnginePartDependencies,
    AutoCloseable {
    private val providers = providers.toList()
    private val lock = Any()
    private val instances = linkedMapOf<EnginePartProvider, EnginePart>()
    private val constructing = mutableSetOf<EnginePartProvider>()
    private var closed = false

    fun <T : Any> of(type: KClass<T>): List<T> = providers.filter { type in it.binds }.map { type.java.cast(part(it)) }

    fun part(provider: EnginePartProvider): EnginePart =
        synchronized(lock) {
            check(!closed) { "Engine parts are closed" }
            require(provider in providers) { "Engine part belongs to another deployment" }
            instances[provider] ?: run {
                check(constructing.add(provider)) { "Engine part constructor cycle through ${provider.type.qualifiedName}" }
                try {
                    provider.create(this).also { instances[provider] = it }
                } finally {
                    constructing.remove(provider)
                }
            }
        }

    override fun <T : Any> get(type: KClass<T>): T =
        synchronized(lock) {
            check(!closed) { "Engine parts are closed" }
            val matching = providers.filter { type in it.binds }
            if (matching.isEmpty()) external(type)?.let { return@synchronized type.java.cast(it) }
            check(matching.size == 1) { "Engine needs one provider for ${type.qualifiedName}, found ${matching.size}" }
            type.java.cast(part(matching.single()))
        }

    override fun close() {
        val closing =
            synchronized(lock) {
                if (closed) return
                closed = true
                val unique = Collections.newSetFromMap(IdentityHashMap<EnginePart, Boolean>())
                instances.values
                    .toList()
                    .asReversed()
                    .filter(unique::add)
                    .filterIsInstance<AutoCloseable>()
                    .also { instances.clear() }
            }
        var first: Throwable? = null
        for (part in closing) {
            try {
                part.close()
            } catch (failure: Throwable) {
                if (first == null) first = failure else first.addSuppressed(failure)
            }
        }
        first?.let { throw it }
    }
}
