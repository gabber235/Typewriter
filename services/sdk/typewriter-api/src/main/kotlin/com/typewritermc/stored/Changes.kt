package com.typewritermc.stored

import com.typewritermc.identity.Protagonist
import com.typewritermc.types.TypewriterType

/** A field address and its captured subject. The realm resolves the field in its current publication. */
@TypewriterType(id = "f0700a76e77d403e89e986445f22dcfb")
data class Changes(
    val resource: String,
    val path: String,
    val protagonist: Protagonist?,
    val guarded: Boolean = false,
) : Write {
    override fun WriteContext.run() {
        if (this@Changes != NONE) (this as ChangeScope).applyChanges(this@Changes)
    }

    companion object {
        val NONE = Changes("", "", null)
    }
}

internal interface ChangeScope {
    fun applyChanges(changes: Changes)
}
