package com.typewritermc.extensions.conformance

import com.typewritermc.authoring.Carrier
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Annotation
import com.typewritermc.elements.tintedGround
import com.typewritermc.expression.accent
import com.typewritermc.expression.label
import com.typewritermc.library.GraphPage
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.asPresentationColor
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import skirout.editor.v1.catalog.PresentationRole

/** An annotation of an extension: it stands on every graph page, and publishing leaves it out. */
@TypewriterType(id = "72465d189e558a91464973fb6f1b29a4")
@TypewriterDisplay(name = "Synthetic Remark", icon = "material-symbols:flag", color = "#E91E63")
data class SyntheticRemark(
    override val page: Ref<PageElements.Element, GraphPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val settled: Boolean = false,
) : Annotation

/** An entry of an extension that carries what lies on it, and that the game gets like any other entry. */
@TypewriterType(id = "8ce223d7fa556c25c3a20b46b0947b65")
@TypewriterDisplay(name = "Synthetic Stage", icon = "material-symbols:theater-comedy", color = "#009688")
data class SyntheticStage(
    override val page: Ref<PageElements.Element, SyntheticPage>,
    override val name: String,
    override val placement: GraphPlacement,
) : ConformanceEntry,
    Carrier

object SyntheticStageLook : Authoring {
    val read =
        SyntheticStageDefinition.presentation(roles = setOf(PresentationRole.ITEM)) {
            tintedGround(appearance.accent.asPresentationColor()) { text(appearance.label) }
        }
}
