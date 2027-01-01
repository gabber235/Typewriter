package com.typewritermc.engine.pages

import com.typewritermc.discovery.Authoring

/** Formulas read these by their name and nothing else leads to them, so without one they do nothing. */
object NamedValueAuthoring : Authoring {
    val variable = VariableDefinition.rules { name { nonEmpty() } }

    val definition = DefinitionDefinition.rules { name { nonEmpty() } }
}
