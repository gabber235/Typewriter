package com.typewritermc.configurations

import com.typewritermc.authoring.defaultLabel
import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.library.ImportsSdkProvider
import skirout.editor.v1.catalog.PresentationRole

/** Preserve section order so the first applicable set is visible first. */
object ConfigurationWorkspace : Authoring {
    val workspace =
        ConfigurationsDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            sets { list() }
        }
}

/** Every applied style shares the same resource name and scope controls. */
object ConfigurationNaming : ConfigurationDisplay {
    override fun ConfigurationDisplayScope.label() = name.orIfBlank(defaultLabel())
}

object ConfigurationInspector : Authoring {
    val metadata =
        ConfigurationSetDefinition.presentation {
            section {
                name { textInput() }
                scope {
                    label("Where it counts")
                    polymorphicInput()
                }
                imports(using = ImportsSdkProvider)
            }
        }
}
