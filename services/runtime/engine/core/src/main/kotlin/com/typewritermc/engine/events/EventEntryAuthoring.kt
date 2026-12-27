package com.typewritermc.engine.events

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.formula.EntryInputDefinition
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
        EntryInputDefinition.presentation {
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
}

/** The panel puts a row here for each input of the entry a link leads to. */
private const val LINK_INPUTS = "chain.link.inputs"
