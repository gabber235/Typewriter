package com.typewritermc.stored

import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleSlot
import com.typewritermc.identity.Identity
import kotlin.reflect.typeOf

/** One invocation's stored view. Snapshot matching and suspending reads share the same places and absence. */
interface StoredReads {
    fun peek(place: Place): RuleAnswer<Stored?> = RuleAnswer.Pending

    suspend fun read(place: Place): Stored?

    companion object {
        val slot = RuleSlot("com.typewritermc.stored.StoredReads", typeOf<StoredReads>())
    }
}

/** Stored records enter the same provider graph as external capabilities and ordinary computed requirements. */
fun storedRuleProviders(shapes: List<StoredShape<*>>): List<RuleProvider> =
    shapes.map { shape ->
        object : RuleProvider {
            override val id = "stored:${shape.type}"
            override val inputs = listOf(RuleInput(StoredReads.slot.name, StoredReads.slot.type)) + shape.inputs
            override val result = shape.type

            private fun address(values: List<Any?>): Place =
                shape.address(
                    shape.inputs.zip(values.drop(1)).associate { (input, value) ->
                        input.name to
                            when (value) {
                                is Identity -> {
                                    Owner.One(value)
                                }

                                is Set<*> -> {
                                    Owner.Group(
                                        value.map { requireNotNull(it as? Identity) { "A stored key must contain identities" } }.toSet(),
                                    )
                                }

                                else -> {
                                    error("A stored key must be an identity")
                                }
                            }
                    },
                )

            override fun peek(values: List<Any?>): RuleAnswer<Any?> = (values.first() as StoredReads).peek(address(values))

            override suspend fun resolve(values: List<Any?>): Any? = (values.first() as StoredReads).read(address(values))
        }
    }
