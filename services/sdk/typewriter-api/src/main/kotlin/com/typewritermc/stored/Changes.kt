package com.typewritermc.stored

import com.typewritermc.identity.InstancePath
import com.typewritermc.types.TypewriterType

/**
 * A field address and typed portable context values. The realm resolves the field in its current publication. Whoever makes
 * them is given what the `let`s named in [keeps] were, so it waits until the realm made them. [overridden] is what the
 * variables they read with `.current` read as where the entry ran, which is no text for one that no override changed there.
 * They were tried there to find those, so with a [seed] they roll the same and name new things the same when they are made.
 */
@TypewriterType(id = "f0700a76e77d403e89e986445f22dcfb")
data class Changes(
    val resource: String,
    val path: String,
    val inputs: Map<String, String>,
    val instance: InstancePath = InstancePath(),
    val keeps: Set<String> = emptySet(),
    val overridden: Map<String, String> = emptyMap(),
    val seed: String = "",
) : Write {
    override fun WriteContext.run() {
        if (this@Changes != NONE) (this as ChangeScope).applyChanges(this@Changes)
    }

    companion object {
        val NONE = Changes("", "", emptyMap())
    }
}

internal interface ChangeScope {
    fun applyChanges(changes: Changes)
}
