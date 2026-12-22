package com.typewritermc.events

import kotlin.reflect.KType

/** A named input of a rule. The complete type preserves generic arguments and optional absence. */
data class RuleInput(
    val name: String,
    val type: KType,
) {
    val optional: Boolean get() = type.isMarkedNullable
}

/**
 * A pure rule maintained for each eligible binding of its receiver and inputs. Discovery supplies the call and its
 * complete signature. A result policy supplies placement, eligible bindings and ownership of the resulting value.
 * An absent answer retires the previous result. A failed or cancelled invocation must never publish an absent answer.
 */
interface MaintainedRule<R : Any, O : Any> : EnginePart {
    /** Stable within an artifact. Used with the binding keys to identify durable work. */
    val id: String
    val receiver: KType
    val inputs: List<RuleInput>
    val result: KType
    val resourceMatch: skirout.editor.v1.type_catalog.ResourceMatch? get() = null

    suspend fun run(
        receiver: R,
        values: List<Any?>,
    ): O?
}
