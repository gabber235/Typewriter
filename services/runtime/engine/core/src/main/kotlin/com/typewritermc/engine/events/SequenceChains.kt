package com.typewritermc.engine.events

import com.typewritermc.authoring.FieldPath
import com.typewritermc.engine.audiences.TriggerAudienceEntryDefinition
import com.typewritermc.engine.audiences.TriggerAudienceEntryFields
import com.typewritermc.engine.pages.SequenceTriggers
import com.typewritermc.engine.values.PROTAGONIST
import com.typewritermc.events.Output
import com.typewritermc.events.Supplied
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
        listOf(ChangingFields.changes, VariableEventEntryFields.changes, DeadlineEventEntryFields.changes, CalendarEventEntryFields.changes)
            .forEach { keeps(it, except = RefusableFields.refused) }
        listOf(EventEntryFields.triggers, EventEntryFields.refused).forEach { links ->
            produces(links) { field(EVENT, EventEntryBind.E) }
        }
        listOf(CancelableEventEntryFields.triggers, CancelableEventEntryFields.refused).forEach { links ->
            produces(links) { field(EVENT, CancelableEventEntryBind.E) }
        }
        listOf(
            FormulaEventEntryFields.triggers,
            FormulaEventEntryFields.refused,
            TriggerAudienceEntryFields.onEnter,
            TriggerAudienceEntryFields.onExit,
        ).forEach { runsForPlayer(it) }
        // The keys of a variable have names of their own, so only its content says what an event about it gives.
        listOf(VariableEventEntryFields.triggers, VariableEventEntryFields.refused).forEach { links ->
            produces(links) { fieldsOf(VariableEventEntryBind.C) }
        }
        listOf(DeadlineEventEntryFields.triggers, DeadlineEventEntryFields.refused).forEach { links ->
            produces(links) { fieldsOf(DeadlineEventEntryBind.C) }
        }
    }
}

/**
 * What an entry that begins a chain for one player gives, when no event says who that is: the player, under the name an
 * event with one player gives them.
 */
val protagonistOutput: Output<Protagonist> = Output(PROTAGONIST, typeOf<Protagonist>())

/** Declares that following a link in the field [links] gives the player the chain begins for, as [protagonistOutput]. */
fun Dynamics.runsForPlayer(links: FieldPath) = produces(links) { field(protagonistOutput.name, ProtagonistDefinition.id.use()) }
