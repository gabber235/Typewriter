package com.typewritermc.engine.events

import com.typewritermc.authoring.PlacementSdkProvider
import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.values.PROTAGONIST
import com.typewritermc.events.StoredVariable
import com.typewritermc.events.WhenServerOff
import com.typewritermc.events.fields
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
import com.typewritermc.presentation.NullableControl
import com.typewritermc.presentation.PresentedField
import com.typewritermc.presentation.ResourceExpr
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

    val variableEventView =
        VariableEventEntryDefinition.presentation {
            name()
            variable()
            runsWhen { description(literal("What starts it. An override can make the variable read as something else for a while.")) }
            remainingFields {
                exclude(server)
                exclude(whenOff)
            }
            showIf({ isForNobody(variable.resource) }) {
                chooseServer(server)
                chooseWhenOff(whenOff)
            }
            placement(using = PlacementSdkProvider)
        }

    val deadlineEventView =
        DeadlineEventEntryDefinition.presentation {
            name()
            remainingFields {
                exclude(server)
                exclude(whenOff)
            }
            showIf({ isForNobody(variable.resource) }) {
                chooseServer(server)
                chooseWhenOff(whenOff)
            }
            placement(using = PlacementSdkProvider)
        }
}

/** The panel puts a row here for each input of the entry a link leads to. */
private const val LINK_INPUTS = "chain.link.inputs"

internal fun chooseServer(field: PresentedField<Engine?, NullableControl<EnginePresentationScope>>) =
    field {
        label("Server")
        description(literal("Which server runs the links. Leave it empty for any server that is on. They run once, not for each player."))
    }

internal fun chooseWhenOff(field: PresentedField<WhenServerOff, EnumControl<WhenServerOff>>) =
    field {
        label("When it is off")
        description(
            literal(
                "What happens to the links when that server is off, or when no server is on if you left it empty. " +
                    "Skip leaves them out. Run once runs them when it starts, one time, also when it missed several. " +
                    "The changes always happen.",
            ),
        )
    }

/** Whether an event about the variable [followed] happens for nobody, so there is no player whose server runs the links. */
private fun isForNobody(followed: ResourceExpr<StoredVariable>) =
    followed.fields.keys
        .any { name eq literal(PROTAGONIST) }
        .not()
        .orElse(literal(false))
