package com.typewritermc.engine.events

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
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
