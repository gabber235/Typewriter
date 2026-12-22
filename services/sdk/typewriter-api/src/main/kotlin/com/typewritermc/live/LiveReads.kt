package com.typewritermc.live

import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleSlot
import com.typewritermc.identity.Identity
import kotlin.reflect.typeOf

/** One run's view of live values. An absent value resolves to null, so a handler that requires it is skipped. */
interface LiveReads {
    fun <T : Live> peek(key: LiveKey<T>): RuleAnswer<T?>

    suspend fun <T : Live> read(key: LiveKey<T>): T?

    /** Asking which handlers could run reads no live value, so it demands none. */
    object Unasked : LiveReads {
        override fun <T : Live> peek(key: LiveKey<T>): RuleAnswer<T?> = RuleAnswer.Pending

        override suspend fun <T : Live> read(key: LiveKey<T>): T? = error("Only a run reads live values")
    }

    companion object {
        val slot = RuleSlot("com.typewritermc.live.LiveReads", typeOf<LiveReads>())
    }
}

/** Live records enter the same provider graph as stored records, addressed by their keys. */
fun liveRuleProviders(shapes: List<LiveShape<*>>): List<RuleProvider> = shapes.map { liveRuleProvider(it) }

private fun <T : Live> liveRuleProvider(shape: LiveShape<T>): RuleProvider =
    object : RuleProvider {
        override val id = "live:${shape.type}"
        override val inputs = listOf(RuleInput(LiveReads.slot.name, LiveReads.slot.type)) + shape.inputs
        override val result = shape.type

        private fun key(values: List<Any?>): LiveKey<T> =
            LiveKey(shape.declaration, shape.inputs.zip(values.drop(1)).associate { (input, value) -> input.name to value as Identity })

        override fun peek(values: List<Any?>): RuleAnswer<Any?> = (values.first() as LiveReads).peek(key(values))

        override suspend fun resolve(values: List<Any?>): Any? = (values.first() as LiveReads).read(key(values))
    }
