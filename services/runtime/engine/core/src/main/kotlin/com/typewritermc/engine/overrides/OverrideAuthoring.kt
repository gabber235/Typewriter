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
                    description(literal("How long it goes on after that is no longer true."))
                }
            }
            EntrySteps.own {
                variable { description(literal("What reads as something else for a while. What is saved stays as it is.")) }
                slot(OVERRIDE_TARGET)
                result {
                    label("Value")
                    description(literal("What it reads as. `value` is what it would be without this override."))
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
