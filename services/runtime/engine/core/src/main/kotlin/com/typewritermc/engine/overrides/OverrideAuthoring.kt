package com.typewritermc.engine.overrides

import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.EntrySteps
import com.typewritermc.elements.entryInspector
import com.typewritermc.expression.literal
import com.typewritermc.formula.Var
import com.typewritermc.presentation.Control
import com.typewritermc.presentation.PlainChoice
import com.typewritermc.presentation.PresentedField
import com.typewritermc.presentation.invoke

/** How a creator edits an override. */
object OverrideAuthoring : Authoring {
    /** The fields and keys to choose from follow from the variable, which only the panel can look at while a creator edits. */
    val override =
        OverrideEntryDefinition.entryInspector {
            EntrySteps.runs {
                lastsWhile(during)
                keepLonger {
                    label("Keep for")
                    description(literal("Keeps the override active after the condition becomes false. Use zero to end it right away."))
                }
            }
            EntrySteps.own {
                variable { description(literal("Choose which variable to change for a while. The override leaves its saved value alone.")) }
                slot(OVERRIDE_TARGET)
                result {
                    label("Value")
                    description(literal("Set a temporary value. Use `value` in a formula to read the value before this override applies."))
                }
            }
        }

    val shown = ShownEntryDefinition.entryInspector { EntrySteps.runs { lastsWhile(during) } }
}

/** Counts always, never, or for as long as a formula says so. */
private fun <C, S : Control> lastsWhile(during: PresentedField<Var<Boolean, C>, S>) =
    during {
        label("Counts")
        choicesOrFormula(formula = "While", PlainChoice("always", "Always", literal(true)), PlainChoice("never", "Never", literal(false)))
    }

/** The panel puts the field of the variable and a row for each of its keys here. */
private const val OVERRIDE_TARGET = "override.target"
