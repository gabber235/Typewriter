package com.typewritermc.elements

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.defaultAccent
import com.typewritermc.authoring.defaultLabel
import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.accent
import com.typewritermc.expression.color
import com.typewritermc.expression.label
import com.typewritermc.expression.literal
import com.typewritermc.expression.name
import com.typewritermc.expression.orElse
import com.typewritermc.expression.replaceRegex
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.shortcuts.substringBefore
import com.typewritermc.expression.shortcuts.trim
import com.typewritermc.presentation.PresentationInsets
import com.typewritermc.presentation.Spacing
import com.typewritermc.presentation.TextLines
import com.typewritermc.presentation.asPresentationColor
import com.typewritermc.presentation.literalColor
import com.typewritermc.presentation.textParagraph
import com.typewritermc.types.Color
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.presentation.PresentationAlignment
import skirout.editor.v1.presentation.PresentationTextOverflow

object AnnotationRules : Authoring {
    val noteRules =
        NoteDefinition.rules {
            placement { initialize { GraphPlacement(width = 5, height = 3) } }
            color { opaque() }
        }

    val areaRules =
        AreaDefinition.rules {
            placement { initialize { GraphPlacement(width = 8, height = 5) } }
            color { opaque() }
        }
}

/** The signs of markdown that a line starts with, and those around its words. */
private const val MARKUP = "^[#>\\s]+|[*`]"

/** A note without a name goes by its first line, as a person would look for it. */
object NoteNaming : NoteDisplay {
    override fun NoteDisplayScope.label() =
        name.orIfBlank(
            text
                .substringBefore("\n")
                .replaceRegex(MARKUP, "")
                .trim()
                .orIfBlank(defaultLabel()),
        )

    override fun NoteDisplayScope.accent() = color.orElse(defaultAccent())
}

object AreaNaming : AreaDisplay {
    override fun AreaDisplayScope.label() = name.orIfBlank(defaultLabel())

    override fun AreaDisplayScope.accent() = color.orElse(defaultAccent())
}

object NoteInspector : Authoring {
    val noteView =
        NoteDefinition.presentation {
            section {
                text {
                    label("Text")
                    textInput {
                        lines(TextLines.Multiple(minimum = 4))
                        placeholder("Leave a note for other editors")
                    }
                }
                color {
                    label("Color")
                    colorInput { includeAlpha(false) }
                }
                remainingFields()
            }
        }
}

object AreaInspector : Authoring {
    val areaView =
        AreaDefinition.presentation {
            section {
                name {
                    label("Title")
                    textInput { onComplete { value.trim() } }
                }
                color {
                    label("Color")
                    colorInput { includeAlpha(false) }
                }
                remainingFields()
            }
        }
}

object NoteLook : Authoring {
    val read =
        NoteDefinition.presentation(roles = setOf(PresentationRole.ITEM)) {
            paperSheet(appearance.accent.asPresentationColor()) { markdown(expressions.text.orElse(literal(""))) }
        }

    val written =
        NoteDefinition.presentation(roles = setOf(PresentationRole.ITEM_EDITOR)) {
            paperSheet(appearance.accent.asPresentationColor()) {
                text {
                    textInput {
                        lines(TextLines.Multiple())
                        textStyle(sheetWords)
                        placeholder("Write something")
                        noIcon()
                        noBorder()
                        fill(literalColor(Color(0u)))
                        padding(PresentationInsets.all(Spacing.NONE))
                    }
                }
            }
        }
}

object AreaLook : Authoring {
    val read =
        AreaDefinition.presentation(roles = setOf(PresentationRole.ITEM)) {
            tintedGround(appearance.accent.asPresentationColor()) {
                align(PresentationAlignment.TOP_START) {
                    text(
                        expressions.name.orElse(literal("")),
                        groundTitle,
                        textParagraph(maxLines = 1, overflow = PresentationTextOverflow.ELLIPSIS),
                    )
                }
            }
        }

    val written =
        AreaDefinition.presentation(roles = setOf(PresentationRole.ITEM_EDITOR)) {
            tintedGround(appearance.accent.asPresentationColor()) {
                align(PresentationAlignment.TOP_START) {
                    name {
                        textInput {
                            textStyle(groundTitle)
                            placeholder("Title")
                            noIcon()
                            noBorder()
                            fill(literalColor(Color(0u)))
                            padding(PresentationInsets.all(Spacing.NONE))
                            onComplete { value.trim() }
                        }
                    }
                }
            }
        }
}
