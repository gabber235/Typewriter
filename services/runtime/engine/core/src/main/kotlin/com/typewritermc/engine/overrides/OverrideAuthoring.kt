package com.typewritermc.engine.overrides

import com.typewritermc.authoring.PlacementSdkProvider
import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.literal

/** How a creator edits an override. */
object OverrideAuthoring : Authoring {
    /** The fields and keys to choose from follow from the variable, which only the panel can look at while a creator edits. */
    val override =
        OverrideEntryDefinition.presentation {
            name()
            variable { description(literal("What reads as something else for a while. What is saved stays as it is.")) }
            slot(OVERRIDE_TARGET)
            during { description(literal("It reads as something else as long as this is true.")) }
            result {
                label("Value")
                description(literal("What it reads as. `value` is what it would be without this override."))
            }
            keepLonger { description(literal("How long it goes on after During is no longer true.")) }
            remainingFields {
                exclude(field)
                exclude(keys)
            }
            placement(using = PlacementSdkProvider)
        }
}

/** The panel puts the field of the variable and a row for each of its keys here. */
private const val OVERRIDE_TARGET = "override.target"
