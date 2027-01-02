package com.typewritermc.searches

import com.typewritermc.authoring.defaultAccent
import com.typewritermc.authoring.defaultIcon
import com.typewritermc.authoring.defaultLabel
import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.name
import com.typewritermc.expression.orElse
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.shortcuts.trim
import com.typewritermc.library.inspectorLayout
import skirout.editor.v1.catalog.PresentationRole

/** A search names itself and marks itself with its own color and icon. */
object SavedSearchNaming : SavedSearchDisplay {
    override fun SavedSearchDisplayScope.label() = name.orIfBlank(defaultLabel())

    override fun SavedSearchDisplayScope.accent() = color.orElse(defaultAccent())

    override fun SavedSearchDisplayScope.icon() = icon.orElse(defaultIcon())
}

object SavedSearchesWorkspace : Authoring {
    val workspace =
        SavedSearchesDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            searches { list() }
        }
}

object SavedSearchInspector : Authoring {
    val searchView =
        SavedSearchDefinition.presentation {
            inspectorLayout {
                section {
                    name {
                        label("Name")
                        textInput { onComplete { value.trim() } }
                    }
                    color {
                        label("Color")
                        colorInput { includeAlpha(false) }
                    }
                    narrows {
                        label("Inside of")
                        nullableInput { value { linkInput() } }
                    }
                    remainingFields {
                        exclude(section)
                        // The search bar writes it. Its types and link ends are IDs nobody can type.
                        exclude(filter)
                    }
                }
            }
        }
}
