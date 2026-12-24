package com.typewritermc.engine.audiences

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring

/** What a creator starts from when adding an audience entry: everyone is inside, and joining counts as entering. */
object AudienceEntryAuthoring : Authoring {
    val formula = FormulaAudienceEntryDefinition.rules { criterion { initialize { true } } }

    val trigger = TriggerAudienceEntryDefinition.rules { fireOnJoin { initialize { true } } }
}
