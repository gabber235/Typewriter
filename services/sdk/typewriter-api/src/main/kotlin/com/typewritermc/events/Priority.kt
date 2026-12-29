package com.typewritermc.events

import com.typewritermc.configuration.default
import com.typewritermc.configurations.configured
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Entry
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/**
 * An entry that has a say in something others have a say in too: what happens to an event, or what a variable reads as. Its
 * [Priority] says whose counts, and is set for the whole realm, a book, a page or the entry itself.
 */
interface Prioritized : Entry

/** Of two entries about the same event or variable, the one with the highest [priority] has the last word. */
@TypewriterType(id = "74d94ae6fb504aeea11535e277545e0b")
@TypewriterDisplay(
    name = "Priority",
    description = "Which event or override has the last word. The highest number does.",
    icon = "material-symbols:low-priority",
)
data class Priority(
    val priority: Int,
)

object PriorityAuthoring : Authoring {
    val priority = PrioritizedDefinition.configured(PriorityDefinition)
    val rules = PriorityDefinition.rules { priority { default(0) } }
}
