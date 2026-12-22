package com.typewritermc.engine.pages

import com.typewritermc.authoring.PlacementSdkProvider
import com.typewritermc.discovery.Authoring
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.presentation.GraphDirection

/**
 * Supplies inherited inspector composition for core entry roles.
 *
 * Priority zero leaves specialized presentations ahead of these defaults. Placement uses its SDK provider,
 * allowing authored entry inspectors to share the core layout without owning panel widget policy.
 */
object CoreEntryInspectors : Authoring {
    val sequenceEntryView =
        SequenceEntryDefinition.presentation {
            name()
            remainingFields()
            placement(using = PlacementSdkProvider)
        }

    val staticEntryView =
        StaticEntryDefinition.presentation {
            name()
            remainingFields()
            placement(using = PlacementSdkProvider)
        }

    val manifestEntryView =
        ManifestEntryDefinition.presentation {
            name()
            remainingFields()
            placement(using = PlacementSdkProvider)
        }

    val sceneEntryView =
        SceneEntryDefinition.presentation {
            name()
            remainingFields()
            placement(using = PlacementSdkProvider)
        }
}

object SequencePageEditor : Authoring {
    val sequencePageView =
        SequencePageDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            elements { graph(GraphDirection.LEFT_TO_RIGHT) }
        }
}

object ScenePageEditor : Authoring {
    val scenePageView =
        ScenePageDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            elements { timeline() }
        }
}

object StaticPageEditor : Authoring {
    val staticPageView =
        StaticPageDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            elements { graph(GraphDirection.BOTTOM_TO_TOP) }
        }
}

object ManifestPageEditor : Authoring {
    val manifestPageView =
        ManifestPageDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            elements { graph(GraphDirection.TOP_TO_BOTTOM) }
        }
}
