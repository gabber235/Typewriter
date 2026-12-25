package com.typewritermc.stored

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.formula.Var
import com.typewritermc.types.TypewriterType

/** What a requirement reads: the value a write leaves, and the one it found. Without a stored value each is the default. */
interface RequirementScope<T> {
    val value: T
    val previous: T
}

/**
 * A rule on every value a write leaves in a stored declaration. It runs once, after everything the write does, and one
 * that does not hold refuses the whole write with [message]. It reads [RequirementScope] and nothing that can change by
 * itself, so a write is judged only by what it wrote.
 */
@TypewriterType(id = "0c1f5f3b8a0f4c6db7c5f1b64f0b9a27")
data class Requirement<T>(
    val condition: Var<Boolean, RequirementScope<T>>,
    /** What the player reads. Empty gives a general text. */
    val message: Var<String, RequirementScope<T>> = Var.Value(""),
)

/** What a creator starts from when adding a requirement. */
object RequirementAuthoring : Authoring {
    val requirement = RequirementDefinition.rules { message { initialize { "" } } }
}
