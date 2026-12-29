package com.typewritermc.library

import com.typewritermc.authoring.PlacementSdkProvider
import com.typewritermc.configuration.default
import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.accent
import com.typewritermc.expression.color
import com.typewritermc.expression.emptyListExpression
import com.typewritermc.expression.icon
import com.typewritermc.expression.label
import com.typewritermc.expression.literal
import com.typewritermc.expression.map
import com.typewritermc.expression.name
import com.typewritermc.expression.orElse
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.shortcuts.trim
import com.typewritermc.expression.target
import com.typewritermc.presentation.ContainerStyle
import com.typewritermc.presentation.DisplayDelay
import com.typewritermc.presentation.EditorContext
import com.typewritermc.presentation.Layout
import com.typewritermc.presentation.PresentationBorder
import com.typewritermc.presentation.PresentationRadius
import com.typewritermc.presentation.Spacing
import com.typewritermc.presentation.ambientBackground
import com.typewritermc.presentation.asPresentationColor
import com.typewritermc.presentation.icon
import com.typewritermc.presentation.literalColor
import com.typewritermc.presentation.monochromeOn
import com.typewritermc.presentation.on
import com.typewritermc.presentation.over
import com.typewritermc.presentation.resource
import com.typewritermc.presentation.resourceHeading
import com.typewritermc.presentation.searchChip
import com.typewritermc.presentation.stateColor
import com.typewritermc.presentation.stateTransition
import com.typewritermc.presentation.themeColor
import com.typewritermc.presentation.transition
import com.typewritermc.presentation.withAlpha
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.presentation.GraphDirection
import skirout.editor.v1.presentation.PresentationAlignment
import skirout.editor.v1.presentation.PresentationInteractionState.FOCUSED
import skirout.editor.v1.presentation.PresentationInteractionState.HOVERED
import skirout.editor.v1.presentation.PresentationInteractionState.SELECTED
import skirout.editor.v1.presentation.PresentationThemeColor.FOCUS_OUTLINE

object TagRules : Authoring {
    val rules =
        TagDefinition.rules {
            color { initialize { Color(0xff9e9e9eu) } }
        }
}

object TagInspectorPresentation : Authoring {
    val tagView =
        TagDefinition.presentation {
            val tagOptions = libraryTagCollectionSource()
            inspectorLayout {
                resourceHeading(title = appearance.label, color = appearance.accent)
                inspectorSection("name", "Name", input = name.input) {
                    name { textInput { onComplete { value.trim() } } }
                }
                inspectorSection("color", "Color", input = color.input) {
                    color { colorInput { includeAlpha(false) } }
                }
                inspectorSection("parents", "Direct Parents", input = parents.input) {
                    parents { collectionInput { items { linkInput() } } }
                }
                tagInheritanceSection("inheritance", "Inheritance", tagOptions, expressions.parents.map { target })
                inspectorSection("placement", "Placement", input = placement.input) {
                    placement(using = PlacementSdkProvider)
                }
                remainingFields {
                    exclude(taxonomy)
                }
            }
        }
}

/** The tags section: every tag placed on a graph, with edges from the parents links among them. */
object TaxonomyWorkspace : Authoring {
    val taxonomyView =
        TaxonomyDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            tags { graph(GraphDirection.TOP_TO_BOTTOM) }
        }
}

object TagGraphNodePresentation : Authoring {
    val tagView =
        TagDefinition.presentation(roles = setOf(PresentationRole.ITEM)) {
            tagGraphSurface {
                librarySubjectLayout(appearance.label) { icon(appearance.icon) }
            }
        }
}

object TagReferencePresentation : Authoring {
    val tagView =
        TagDefinition.presentation(roles = setOf(PresentationRole.REFERENCE_PREVIEW)) {
            librarySubjectLayout(appearance.label) { icon(appearance.icon) }
        }
}

private fun TagPresentationScope.tagGraphSurface(body: Layout.() -> Unit) {
    val accent = appearance.accent.asPresentationColor()
    // Lines and the dots of the canvas run below it, so nothing may shine through.
    val ground = ambientBackground()
    val background =
        stateColor(accent.withAlpha(0.2).over(ground)) {
            whenAll(SELECTED, HOVERED, color = accent.withAlpha(0.7).over(ground))
            whenAll(SELECTED, color = accent)
            whenAll(HOVERED, color = accent.withAlpha(0.5).over(ground))
        }
    val foreground =
        stateColor(accent) {
            whenAll(HOVERED, color = ambientBackground().monochromeOn())
            whenAll(SELECTED, color = ambientBackground().on())
        }
    val outline =
        stateColor(accent) {
            whenAll(FOCUSED, color = themeColor(FOCUS_OUTLINE))
            whenAll(SELECTED, color = literalColor(Color(0u)))
        }
    container(
        ContainerStyle(
            background = background,
            foreground = foreground,
            border = PresentationBorder.All(width = 2.0, color = outline),
            radius = PresentationRadius.Large,
            transition = stateTransition(transition(DisplayDelay(100))),
        ),
    ) {
        align(PresentationAlignment.CENTER, body)
    }
}

object PageRules : Authoring {
    val rules =
        PageDefinition.rules {
            priority { default(0) }
        }
}

object PageInspectorPresentation : Authoring {
    val pageView =
        PageDefinition.presentation {
            inspectorLayout {
                resourceHeading(title = appearance.label, color = appearance.accent)
                inspectorSection("book", "Book", input = book.input) {
                    book { linkInput() }
                }
                inspectorSection("name", "Name", input = name.input) {
                    name { textInput { onComplete { value.trim() } } }
                }
                inspectorSection("chapter", "Chapter", input = chapter.input) {
                    chapter { textInput { onComplete { value.trim() } } }
                }
                inspectorSection("priority", "Priority", input = priority.input) {
                    priority { numericInput() }
                }
                remainingFields {
                    exclude(elements)
                }
            }
        }
}

object PageReferencePresentation : Authoring {
    val pageView =
        PageDefinition.presentation(roles = setOf(PresentationRole.REFERENCE_PREVIEW)) {
            librarySubjectLayout(appearance.label) { icon(appearance.icon) }
        }
}

/**
 * Parent tag chips under the Tag's name in search rows and pickers; the host draws the name, accent and icon. Each chip
 * shows another resource, a parent Tag, so it reads that Tag's own fields rather than the subject's appearance.
 */
object TagSearchPresentation : Authoring {
    val tagView =
        TagDefinition.presentation(roles = setOf(PresentationRole.REFERENCE_PICKER_RESULT, PresentationRole.RESOURCE_SEARCH_RESULT)) {
            repeated<Ref<TagParents.Child, Tag>, Ref<TagParents.Child, Tag>>(
                expressions.parents.map { this }.orElse(emptyListExpression()),
            ) {
                clippedRow(spacing = Spacing(4.0))
                val parent = item.resource
                showIf(parent.exists) {
                    searchChip(
                        parent.fields.name.orIfBlank("Unnamed tag"),
                        parent.fields.color
                            .orElse(literal(Color(0xff9e9e9eu)))
                            .asPresentationColor(),
                    )
                }
            }
        }
}

/** Where a Page sits, under its name in search rows and pickers; the host draws the name, accent and icon. */
object PageSearchPresentation : Authoring {
    val pageView =
        PageDefinition.presentation(roles = setOf(PresentationRole.REFERENCE_PICKER_RESULT, PresentationRole.RESOURCE_SEARCH_RESULT)) {
            val page = subject.resource<Page>()
            val origin = context.read(EditorContext.activeResource)
            val accent = appearance.accent.asPresentationColor()
            pageLocation(
                page = page,
                active = origin,
                includePage = literal(false),
                part = { searchChip(it, accent) },
                separator = { icon(literal("material-symbols:chevron-right-rounded")) },
            )
        }
}
