package com.typewritermc.library

import com.typewritermc.authoring.PlacementSdkProvider
import com.typewritermc.authoring.defaultLabel
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.cardGround
import com.typewritermc.elements.cardIcon
import com.typewritermc.elements.cardMiddle
import com.typewritermc.elements.cardTitle
import com.typewritermc.elements.cardWords
import com.typewritermc.expression.kind
import com.typewritermc.expression.label
import com.typewritermc.expression.name
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.shortcuts.trim
import com.typewritermc.presentation.about
import com.typewritermc.presentation.summary
import skirout.editor.v1.catalog.PresentationRole

/** Every inlet and outlet names itself. */
object PointNaming : PointDisplay {
    override fun PointDisplayScope.label() = name.orIfBlank(defaultLabel())
}

/** An inlet or outlet stands on its page as the entries around it do. */
object PointGraphNodePresentation : Authoring {
    val pointView =
        PointDefinition.presentation(roles = setOf(PresentationRole.ITEM)) {
            cardGround {
                cardMiddle { cardWords(icon = { cardIcon() }, title = { cardTitle(appearance.label) }) }
            }
        }
}

object PointAbout : Authoring {
    val about = PointDefinition.about { summary(appearance.kind) }
}

object InletInspectorPresentation : Authoring {
    val inletView =
        InletDefinition.presentation {
            name {
                label("name")
                textInput { onComplete { value.trim() } }
            }
            remainingFields {
                exclude(book)
                exclude(page)
                exclude(replaced)
            }
            placement(using = PlacementSdkProvider)
        }
}

object OutletInspectorPresentation : Authoring {
    val outletView =
        OutletDefinition.presentation {
            name {
                label("name")
                textInput { onComplete { value.trim() } }
            }
            remainingFields {
                exclude(book)
                exclude(page)
                exclude(connects)
            }
            placement(using = PlacementSdkProvider)
        }
}

/** Which use took the place of what the book was made from is for saved data to know, not for a creator to fill in. */
object ReusableInspectorPresentation : Authoring {
    val reusableView =
        ReusableDefinition.presentation {
            remainingFields { exclude(first) }
        }
}
