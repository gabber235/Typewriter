package com.typewritermc.extensions.basic.entries.sequence

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.extensions.basic.entries.sequence.actions.RandomTriggerGateEntryDefinition
import com.typewritermc.extensions.basic.entries.sequence.actions.SimpleMessageActionEntryDefinition
import com.typewritermc.extensions.basic.entries.sequence.actions.WeightedLinkDefinition
import com.typewritermc.extensions.basic.entries.sequence.actions.WeightedRandomTriggerGateEntryDefinition
import com.typewritermc.extensions.basic.entries.sequence.events.IntervalEventEntryDefinition

/** What a creator starts from when adding an entry. */
object SequenceEntryAuthoring : Authoring {
    val interval = IntervalEventEntryDefinition.rules { interval { initialize { 20 } } }

    val message = SimpleMessageActionEntryDefinition.rules { message { initialize { "" } } }

    val randomGate = RandomTriggerGateEntryDefinition.rules { amount { initialize { 1 } } }

    val weightedGate = WeightedRandomTriggerGateEntryDefinition.rules { amount { initialize { 1 } } }

    val weightedLink = WeightedLinkDefinition.rules { weight { initialize { 1 } } }
}
