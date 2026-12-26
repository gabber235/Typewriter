package com.typewritermc.engine.events

import com.typewritermc.engine.audiences.AudienceTriggers
import com.typewritermc.engine.audiences.TriggerAudienceEntryDefinition
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider

/** Which links lead a chain on, which of the core entries begin one, and what each gives the entries after it. */
@TypewriterDynamicProvider
object SequenceChains : DynamicProvider {
    override fun Dynamics.register() {
        chains(SequenceTriggers.contract.id)
        chains(AudienceTriggers.contract.id)

        begins(EventEntryDefinition.id)
        begins(CancelableEventEntryDefinition.id)
        begins(FormulaEventEntryDefinition.id)
        begins(VariableEventEntryDefinition.id)
        begins(DeadlineEventEntryDefinition.id)
        begins(CalendarEventEntryDefinition.id)
        begins(TriggerAudienceEntryDefinition.id)

        refuses(RefusableFields.refused)
        listOf(EventEntryFields.triggers, EventEntryFields.refused).forEach { links ->
            produces(links) { field(EVENT, EventEntryBind.E) }
        }
        listOf(CancelableEventEntryFields.triggers, CancelableEventEntryFields.refused).forEach { links ->
            produces(links) { field(EVENT, CancelableEventEntryBind.E) }
        }
    }
}
