package com.typewritermc.authoring

import com.typewritermc.configuration.field
import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.literal
import com.typewritermc.expression.shortcuts.gte
import com.typewritermc.presentation.AppliedPresentation
import com.typewritermc.presentation.NumericInputScope
import com.typewritermc.presentation.PresentationColor
import com.typewritermc.presentation.PresentationReference
import com.typewritermc.presentation.TextStyle
import com.typewritermc.presentation.literalColor
import com.typewritermc.types.Color
import com.typewritermc.types.use
import skirout.editor.v1.presentation.ControlDensity
import skirout.editor.v1.type_catalog.FieldPatternSegment
import skirout.editor.v1.type_catalog.RelativeFieldPattern

private fun NumericInputScope<Int>.coordinateInput(
    axis: String,
    color: PresentationColor,
) {
    prefix {
        text(literal(axis), style = TextStyle(color = color))
    }
    placeholder("00")
    step(1)
    density(ControlDensity.COMPACT)
    selectAllOnFocus(true)
}

object PlacementSdkProvider : Authoring, PresentationReference {
    val graphPlacementRules =
        GraphPlacementDefinition.rules {
            width {
                initialize { GraphPlacement().width }
                positive()
            }
            height {
                initialize { GraphPlacement().height }
                positive()
            }
        }

    val timelineEntryPlacementRules =
        TimelineEntryPlacementDefinition.rules {
            trackIndex { nonNegative() }
        }

    val timelineSegmentPlacementRules =
        TimelineSegmentPlacementDefinition.rules {
            startFrame { nonNegative() }
            endFrame { nonNegative() }
            rule { endFrame gte startFrame }
                .error(
                    "Timeline segment end frame must not precede its start frame",
                    RelativeFieldPattern(segments = listOf(FieldPatternSegment.field("endFrame"))),
                )
        }

    val timelineKeyframePlacementRules =
        TimelineKeyframePlacementDefinition.rules {
            frame { nonNegative() }
        }

    val graphPlacementView =
        GraphPlacementDefinition.presentation(shared = this) {
            row {
                x {
                    semanticLabel(literal("X coordinate"))
                    numericInput {
                        coordinateInput("X", literalColor(Color.parseRgb(Color.Hex.RED)))
                    }
                }
                y {
                    semanticLabel(literal("Y coordinate"))
                    numericInput {
                        coordinateInput("Y", literalColor(Color.parseRgb(Color.Hex.GREEN)))
                    }
                }
                width {
                    semanticLabel(literal("Width"))
                    numericInput {
                        coordinateInput("W", literalColor(Color.parseRgb(Color.Hex.ORANGE)))
                    }
                }
                height {
                    semanticLabel(literal("Height"))
                    numericInput {
                        coordinateInput("H", literalColor(Color.parseRgb(Color.Hex.MEDIUM_PURPLE)))
                    }
                }
            }
            remainingFields()
        }

    val timelineEntryPlacementView =
        TimelineEntryPlacementDefinition.presentation(shared = this) {
            trackIndex {
                label("Track")
                numericInput()
            }
            remainingFields()
        }

    val timelineSegmentPlacementView =
        TimelineSegmentPlacementDefinition.presentation(shared = this) {
            startFrame {
                label("Start frame")
                numericInput()
            }
            endFrame {
                label("End frame")
                numericInput()
            }
            remainingFields()
        }

    val timelineKeyframePlacementView =
        TimelineKeyframePlacementDefinition.presentation(shared = this) {
            frame {
                label("Frame")
                numericInput()
            }
            remainingFields()
        }
}

object PlacementFormSdkProvider : Authoring {
    val placementView =
        PlacementDefinition.presentation {
            value {
                polymorphicInput {
                    form(
                        AppliedPresentation<GraphPlacement>(GraphPlacementDefinition.use, PlacementSdkProvider),
                        literal("Graph"),
                    )
                    form(
                        AppliedPresentation<TimelineEntryPlacement>(TimelineEntryPlacementDefinition.use, PlacementSdkProvider),
                        literal("Timeline entry"),
                    )
                    form(
                        AppliedPresentation<TimelineSegmentPlacement>(TimelineSegmentPlacementDefinition.use, PlacementSdkProvider),
                        literal("Timeline segment"),
                    )
                    form(
                        AppliedPresentation<TimelineKeyframePlacement>(TimelineKeyframePlacementDefinition.use, PlacementSdkProvider),
                        literal("Timeline keyframe"),
                    )
                }
            }
        }
}

object TimelineCuePlacementFormSdkProvider : Authoring {
    val timelineCuePlacementView =
        TimelineCuePlacementDefinition.presentation {
            value {
                polymorphicInput {
                    form(
                        AppliedPresentation<TimelineSegmentPlacement>(TimelineSegmentPlacementDefinition.use, PlacementSdkProvider),
                        literal("Timeline segment"),
                    )
                    form(
                        AppliedPresentation<TimelineKeyframePlacement>(TimelineKeyframePlacementDefinition.use, PlacementSdkProvider),
                        literal("Timeline keyframe"),
                    )
                }
            }
        }
}
