package com.typewritermc.stored

import com.typewritermc.events.EnginePart
import com.typewritermc.events.RuleInput
import kotlin.reflect.KType

/** Generated key metadata lets all hosts address a native record without reflecting its body. */
interface StoredShape<T : Stored> : EnginePart {
    val type: KType
    val declaration: Declaration
    val inputs: List<RuleInput>

    fun keys(value: T): Keys

    fun address(keys: Keys): Place
}
