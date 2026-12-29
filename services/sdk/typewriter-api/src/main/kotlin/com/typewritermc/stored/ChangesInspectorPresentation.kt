package com.typewritermc.stored

import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.literal
import com.typewritermc.presentation.searchDescription

/**
 * Changes are written as a formula, which names what changes. Without one there is nothing to fill in, so the inspector
 * says so instead of showing the address the runtime works with.
 */
object ChangesInspectorPresentation : Authoring {
    val changesView =
        ChangesDefinition.presentation {
            searchDescription(literal("Nothing changes. Try the formula coins += 10."))
        }
}
