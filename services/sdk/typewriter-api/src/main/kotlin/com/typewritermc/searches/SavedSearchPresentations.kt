package com.typewritermc.searches

import com.typewritermc.authoring.defaultAccent
import com.typewritermc.authoring.defaultIcon
import com.typewritermc.authoring.defaultLabel
import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.accent
import com.typewritermc.expression.label
import com.typewritermc.expression.orElse
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.shortcuts.trim
import com.typewritermc.library.inspectorLayout
import com.typewritermc.library.inspectorSection
import com.typewritermc.presentation.resourceHeading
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
                resourceHeading(title = appearance.label, color = appearance.accent)
                inspectorSection("name", "Name", input = name.input) {
                    name { textInput { onComplete { value.trim() } } }
                }
                inspectorSection("color", "Color", input = color.input) {
                    color { colorInput { includeAlpha(false) } }
                }
                inspectorSection("narrows", "Inside of", input = narrows.input) {
                    narrows { nullableInput { value { linkInput() } } }
                }
                remainingFields {
                    exclude(section)
                    // The search bar writes it. Its types and link ends are IDs nobody can type.
                    exclude(filter)
                }
            }
        }
}
