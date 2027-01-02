package com.typewritermc.engine.events

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.EntrySteps
import com.typewritermc.elements.canvasCard
import com.typewritermc.elements.entryInspector
import com.typewritermc.elements.showWhatItChanges
import com.typewritermc.elements.showWhenItRuns
import com.typewritermc.elements.whatItChanges
import com.typewritermc.elements.whenItRuns
import com.typewritermc.engine.values.PROTAGONIST
import com.typewritermc.events.StoredVariable
import com.typewritermc.events.WhenServerOff
import com.typewritermc.events.fields
import com.typewritermc.expression.accent
import com.typewritermc.expression.eq
import com.typewritermc.expression.literal
import com.typewritermc.expression.not
import com.typewritermc.expression.orElse
import com.typewritermc.expression.size
import com.typewritermc.formula.ParameterDefinition
import com.typewritermc.formula.any
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EnginePresentationScope
import com.typewritermc.presentation.EnumControl
import com.typewritermc.presentation.ListControl
import com.typewritermc.presentation.NullableControl
import com.typewritermc.presentation.PresentedField
import com.typewritermc.presentation.ResourceExpr
import com.typewritermc.presentation.asPresentationColor
import com.typewritermc.presentation.invoke
import com.typewritermc.presentation.resource
import com.typewritermc.stored.Changes

/** What a creator starts from when adding an entry. A constructor default is not visible to the editor. */
object EventEntryAuthoring : Authoring {
    val changing =
        ChangingDefinition.rules {
            changes { initialize { Changes.NONE } }
        }

    val triggerable =
        TriggerableDefinition.rules {
            condition { initialize { true } }
        }

    val link =
        LinkDefinition.rules {
            condition { initialize { true } }
        }

    /** A folded input still shows its name, which can be edited there. */
    val inputView =
        ParameterDefinition.presentation {
            node("input", header = { title { name() } }) { remainingFields() }
        }

    /** What a link fills in follows from the entry it leads to, which only the panel can look at while a creator edits. */
    val linkView =
        LinkDefinition.presentation {
            remainingFields { exclude(values) }
            slot(LINK_INPUTS)
        }

    val event =
        EventEntryDefinition.rules {
            condition { initialize { true } }
        }

    val cancelableEvent =
        CancelableEventEntryDefinition.rules {
            condition { initialize { true } }
            cancel { initialize { false } }
        }

    val formulaEvent =
        FormulaEventEntryDefinition.rules {
            formula { initialize { false } }
        }

    val deadlineEvent =
        DeadlineEventEntryDefinition.rules {
            deadline { initialize { null } }
        }

    val triggerableSteps =
        TriggerableDefinition.entryInspector {
            EntrySteps.inputs {
                inputs {
                    label("Inputs")
                    description(literal("Choose what each link can pass to this entry. Every link must fill in the required values."))
                }
            }
            EntrySteps.runs { whenItRuns(condition) }
        }

    val triggerableCard =
        TriggerableDefinition.canvasCard { showWhenItRuns(condition, appearance.accent.asPresentationColor()) }

    val changingCard =
        ChangingDefinition.canvasCard { showWhatItChanges(changes, appearance.accent.asPresentationColor()) }

    val eventCard =
        EventEntryDefinition.canvasCard { showWhenItRuns(condition, appearance.accent.asPresentationColor()) }

    val cancelableEventCard =
        CancelableEventEntryDefinition.canvasCard { showWhenItRuns(condition, appearance.accent.asPresentationColor()) }

    val changingSteps =
        ChangingDefinition.entryInspector {
            EntrySteps.changes { whatItChanges(changes) }
        }

    val refusableSteps = RefusableDefinition.entryInspector { EntrySteps.next { whenRefused(refused) } }

    val linkingSteps =
        LinkingDefinition.entryInspector {
            EntrySteps.next {
                triggers {
                    label("Then")
                    leadsOn()
                }
                whenRefused(refused)
            }
        }

    val eventSteps = EventEntryDefinition.entryInspector { EntrySteps.runs { whenItRuns(condition) } }

    val cancelableEventSteps =
        CancelableEventEntryDefinition.entryInspector {
            EntrySteps.runs { whenItRuns(condition) }
            EntrySteps.own {
                cancel {
                    label("Stops it")
                    description(literal("Blocks the action that caused the event. The links can still run."))
                }
            }
        }

    val variableEventSteps =
        VariableEventEntryDefinition.entryInspector {
            EntrySteps.own {
                variable()
                runsWhen { description(literal("An override can change the value a formula sees without changing the saved value.")) }
                showIf({ isForNobody(variable.resource) }) {
                    chooseServer(server)
                    chooseWhenOff(whenOff)
                }
            }
        }

    val deadlineEventSteps =
        DeadlineEventEntryDefinition.entryInspector {
            EntrySteps.own {
                variable()
                deadline()
                showIf({ isForNobody(variable.resource) }) {
                    chooseServer(server)
                    chooseWhenOff(whenOff)
                }
            }
        }
}

private fun <S> whenRefused(refused: PresentedField<List<Link>, ListControl<S>>) =
    refused {
        label("When it is refused")
        description(literal("These links run instead if the action or its changes are refused. Leave this empty to stop here. " +
            "Players can then see why in chat."))
        leadsOn()
    }

/** Adds a link by what it leads to, so none is ever added that leads nowhere. */
fun <S> ListControl<S>.leadsOn() =
    listInput {
        additions {
            created("New step")
            existing("Link to")
        }
    }

/** The panel puts a row here for each input of the entry a link leads to. */
private const val LINK_INPUTS = "chain.link.inputs"

internal fun chooseServer(field: PresentedField<Engine?, NullableControl<EnginePresentationScope>>) =
    field {
        label("Server")
        description(literal("The links run once on one server. Leave this empty to let any online server run them."))
    }

internal fun chooseWhenOff(field: PresentedField<WhenServerOff, EnumControl<WhenServerOff>>) =
    field {
        label("When it is off")
        description(
            literal(
                "Changes still apply. With Skip, missed links never run. With Run once, the server follows the links for the last " +
                    "missed event when it starts.",
            ),
        )
    }

/** Whether an event about the variable [followed] happens for nobody, so there is no player whose server runs the links. */
private fun isForNobody(followed: ResourceExpr<StoredVariable>) =
    followed.fields.keys
        .any { name eq literal(PROTAGONIST) }
        .not()
        .orElse(literal(false))
