package com.typewritermc.engine.events

import com.typewritermc.authoring.FieldPath
import com.typewritermc.engine.audiences.TriggerAudienceEntryDefinition
import com.typewritermc.engine.audiences.TriggerAudienceEntryFields
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.engine.values.PROTAGONIST
import com.typewritermc.events.Output
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.types.use
import kotlin.reflect.typeOf

/** Which links lead a chain on, which of the core entries begin one, and what each gives the entries after it. */
@TypewriterDynamicProvider
object SequenceChains : DynamicProvider {
    override fun Dynamics.register() {
        chains(SequenceTriggers.contract.id)

        begins(EventEntryDefinition.id)
        begins(CancelableEventEntryDefinition.id)
        begins(FormulaEventEntryDefinition.id)
        begins(VariableEventEntryDefinition.id)
        begins(DeadlineEventEntryDefinition.id)
        begins(CalendarEventEntryDefinition.id)
        begins(TriggerAudienceEntryDefinition.id)

        takes(TriggerableFields.inputs)
        afterChanges(RefusableFields.refused)
        listOf(VariableEventEntryFields.triggers, DeadlineEventEntryFields.triggers, CalendarEventEntryFields.triggers)
            .forEach { afterChanges(it) }
        listOf(EventEntryFields.triggers, EventEntryFields.refused).forEach { links ->
            produces(links) { field(EVENT, EventEntryBind.E) }
        }
        listOf(CancelableEventEntryFields.triggers, CancelableEventEntryFields.refused).forEach { links ->
            produces(links) { field(EVENT, CancelableEventEntryBind.E) }
        }
        listOf(
            FormulaEventEntryFields.triggers,
            FormulaEventEntryFields.refused,
            VariableEventEntryFields.triggers,
            VariableEventEntryFields.refused,
            DeadlineEventEntryFields.triggers,
            DeadlineEventEntryFields.refused,
            CalendarEventEntryFields.triggers,
            CalendarEventEntryFields.refused,
            TriggerAudienceEntryFields.onEnter,
            TriggerAudienceEntryFields.onExit,
        ).forEach { runsForPlayer(it) }
    }
}

/**
 * What an entry that begins a chain for one player gives, when no event says who that is: the player, under the name an
 * event with one player gives them.
 */
val protagonistOutput: Output<Protagonist> = Output(PROTAGONIST, typeOf<Protagonist>())

/** Declares that following a link in the field [links] gives the player the chain begins for, as [protagonistOutput]. */
fun Dynamics.runsForPlayer(links: FieldPath) = produces(links) { field(protagonistOutput.name, ProtagonistDefinition.id.use()) }
