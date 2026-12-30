package com.typewritermc.elements

import com.typewritermc.authoring.defaultLabel
import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.accent
import com.typewritermc.expression.icon
import com.typewritermc.expression.label
import com.typewritermc.expression.literal
import com.typewritermc.expression.name
import com.typewritermc.expression.orElse
import com.typewritermc.expression.shortcuts.neq
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.shortcuts.trim
import com.typewritermc.library.fields
import com.typewritermc.library.pageLocation
import com.typewritermc.presentation.EditorContext
import com.typewritermc.presentation.icon
import com.typewritermc.presentation.resource
import com.typewritermc.presentation.searchDescription
import skirout.editor.v1.catalog.PresentationRole

object ElementSdkProvider : Authoring {
    val elementRules =
        ElementDefinition.rules {
            name { singleLine() }
        }

    /** Formulas name an entry, so it has a name. */
    val entryRules =
        EntryDefinition.rules {
            name { nonEmpty() }
        }
}

/** Every element names itself; accent and icon stay those of its element type. */
object ElementNaming : ElementDisplay {
    override fun ElementDisplayScope.label() = name.orIfBlank(defaultLabel())
}

object ElementInspectorPresentation : Authoring {
    val elementView =
        ElementDefinition.presentation {
            name {
                label("Name")
                textInput { onComplete { value.trim() } }
            }
            remainingFields()
        }
}

object ElementSearchPresentation : Authoring {
    val elementView =
        ElementDefinition.presentation(roles = setOf(PresentationRole.REFERENCE_PICKER_RESULT, PresentationRole.RESOURCE_SEARCH_RESULT)) {
            val element = subject.resource<Element>()
            val page = element.fields.page.resource
            val origin = context.read(EditorContext.activeResource)
            showIf(page.exists) {
                pageLocation(
                    page = page,
                    active = origin,
                    includePage = (page.id neq origin).orElse(literal(true)),
                    part = { searchDescription(it) },
                    separator = { searchDescription(literal("•")) },
                )
            }
        }
}

object ElementGraphNodePresentation : Authoring {
    val elementView =
        ElementDefinition.presentation(roles = setOf(PresentationRole.ITEM)) {
            entryNode(title = appearance.label, icon = appearance.icon, accent = appearance.accent)
        }
}
