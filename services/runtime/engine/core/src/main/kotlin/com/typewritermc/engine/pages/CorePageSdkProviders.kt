package com.typewritermc.engine.pages

import com.typewritermc.authoring.PlacementSdkProvider
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.EntrySteps
import com.typewritermc.elements.entryInspector
import com.typewritermc.presentation.invoke
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.presentation.GraphDirection

/** Every entry of a page of the engine stands somewhere on it. */
object CoreEntryInspectors : Authoring {
    val sequenceEntry = SequenceEntryDefinition.entryInspector { EntrySteps.place { placement(using = PlacementSdkProvider) } }

    val staticEntry = StaticEntryDefinition.entryInspector { EntrySteps.place { placement(using = PlacementSdkProvider) } }

    val manifestEntry = ManifestEntryDefinition.entryInspector { EntrySteps.place { placement(using = PlacementSdkProvider) } }

    val sceneEntry = SceneEntryDefinition.entryInspector { EntrySteps.place { placement(using = PlacementSdkProvider) } }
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
