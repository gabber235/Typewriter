package com.typewritermc.extensions.conformance

import com.typewritermc.authoring.RealmSection
import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.literal
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import skirout.editor.v1.catalog.PresentationRole

/** A section with a page of its own, which therefore stands in the sidebar. */
@TypewriterType(id = "5d0c7be1f2a84b0e9a3164d2c87e5f10")
@TypewriterDisplay(
    name = "Synthetic Board",
    description = "A section with a page",
    icon = "material-symbols:science",
    color = "#7C4DFF",
)
data class SyntheticBoard(
    val title: String = "",
) : RealmSection

/** A section that declares no page and therefore stays internal to its extension. */
@TypewriterType(id = "5d0c7be1f2a84b0e9a3164d2c87e5f11")
@TypewriterDisplay(
    name = "Synthetic Store",
    description = "A section without a page",
    icon = "material-symbols:science",
    color = "#7C4DFF",
)
data class SyntheticStore(
    val title: String = "",
) : RealmSection

object SyntheticBoardEditor : Authoring {
    val syntheticBoardView =
        SyntheticBoardDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            text(literal("The page of the synthetic board"))
        }
}
