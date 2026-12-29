package com.typewritermc.library

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.accent
import com.typewritermc.expression.emptyListExpression
import com.typewritermc.expression.icon
import com.typewritermc.expression.label
import com.typewritermc.expression.literal
import com.typewritermc.expression.map
import com.typewritermc.expression.orElse
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.shortcuts.take
import com.typewritermc.expression.shortcuts.trim
import com.typewritermc.expression.target
import com.typewritermc.presentation.AppliedPresentation
import com.typewritermc.presentation.ContainerStyle
import com.typewritermc.presentation.FontWeight
import com.typewritermc.presentation.IconOptions
import com.typewritermc.presentation.Layout
import com.typewritermc.presentation.PresentationColor
import com.typewritermc.presentation.PresentationInsets
import com.typewritermc.presentation.PresentationRadius
import com.typewritermc.presentation.Spacing
import com.typewritermc.presentation.TextSizing
import com.typewritermc.presentation.TextStyle
import com.typewritermc.presentation.asPresentationColor
import com.typewritermc.presentation.brightnessColor
import com.typewritermc.presentation.createResource
import com.typewritermc.presentation.focusRing
import com.typewritermc.presentation.hoverLift
import com.typewritermc.presentation.icon
import com.typewritermc.presentation.literalColor
import com.typewritermc.presentation.resource
import com.typewritermc.presentation.resourceHeading
import com.typewritermc.presentation.searchChip
import com.typewritermc.presentation.stackedCard
import com.typewritermc.presentation.textParagraph
import com.typewritermc.types.Color
import com.typewritermc.types.CoreIconSdkProvider
import com.typewritermc.types.Icon
import com.typewritermc.types.IconIconifyDefinition
import com.typewritermc.types.IconSvgDefinition
import com.typewritermc.types.Ref
import com.typewritermc.types.use
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.presentation.CrossAxisAlignment
import skirout.editor.v1.presentation.FlexFit
import skirout.editor.v1.presentation.PresentationAlignment
import skirout.editor.v1.presentation.PresentationTextOverflow

object BookConfigurationProvider : Authoring {
    val bookRules =
        BookDefinition.rules {
            title {
                nonBlank()
                singleLine()
            }
            icon { initialize { Icon.Iconify("material-symbols:book") } }
            color {
                initialize { Color(0xff3f51b5u) }
                opaque()
            }
            condition { initialize { true } }
        }
}

object BookInspectorPresentation : Authoring {
    val bookView =
        BookDefinition.presentation {
            val tagOptions = libraryTagCollectionSource()
            inspectorLayout {
                resourceHeading(title = appearance.label, color = appearance.accent)
                inspectorSection("title", "Title", input = title.input) {
                    title { textInput { onComplete { value.trim() } } }
                }
                inspectorSection("icon", "Icon", input = icon.input) {
                    icon {
                        polymorphicInput {
                            form(
                                AppliedPresentation(IconIconifyDefinition.use, CoreIconSdkProvider.iconIconifyView),
                                literal("Iconify"),
                            )
                            form(
                                AppliedPresentation(IconSvgDefinition.use, CoreIconSdkProvider),
                                literal("SVG"),
                            )
                        }
                    }
                }
                inspectorSection("color", "Color", input = color.input) {
                    color { colorInput { includeAlpha(false) } }
                }
                inspectorSection("tags", "Direct Tags", input = tags.input) {
                    tags { collectionInput { items { linkInput(source = tagOptions) } } }
                }
                tagInheritanceSection("effective-tags", "Effective Tags", tagOptions, expressions.tags.map { target })
                remainingFields {
                    exclude(library)
                    exclude(pages)
                }
            }
        }
}

/** The Library: every Book as a card. */
object LibraryWorkspace : Authoring {
    val libraryView =
        LibraryDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            books {
                grid(itemExtent = 210.0, aspectRatio = 0.72, spacing = Spacing(12.0))
            }
        }
}

/** The chapter tree of a Book beside the Book and each of its pages, in the order the creator gave them. */
object BookOutline : Authoring {
    val bookView =
        BookDefinition.presentation(roles = setOf(PresentationRole.NAVIGATOR)) {
            pages {
                tree(path = PageFields.chapter) {
                    group {
                        text(group.name.orElse(literal("")))
                        button(
                            label = literal("New page"),
                            action = createResource(type = PageDefinition.id, owner = BookFields.pages) { PageFields.chapter(group.path) },
                        )
                    }
                }
            }
        }
}

object BookReferencePresentation : Authoring {
    val bookView =
        BookDefinition.presentation(roles = setOf(PresentationRole.REFERENCE_PREVIEW)) {
            librarySubjectLayout(appearance.label) { icon(appearance.icon) }
        }
}

/**
 * Tag chips under the Book's name in search rows and pickers; the host draws the name, accent and icon. Each chip shows
 * a tagged Tag, another resource, so it reads that Tag's own fields rather than the subject's appearance.
 */
object BookSearchPresentation : Authoring {
    val bookView =
        BookDefinition.presentation(roles = setOf(PresentationRole.REFERENCE_PICKER_RESULT, PresentationRole.RESOURCE_SEARCH_RESULT)) {
            val accent = appearance.accent.asPresentationColor()
            repeated<Ref<BookTags.Book, Tag>, Ref<BookTags.Book, Tag>>(bookTags()) {
                clippedRow(spacing = Spacing(4.0))
                val tag = item.resource
                showIf(tag.exists, whenFalse = { searchChip(literal("Unavailable tag"), accent) }) {
                    searchChip(
                        tag.fields.name.orIfBlank("Unnamed tag"),
                        tag.fields.color
                            .orElse(literal(UNTAGGED))
                            .asPresentationColor(),
                    )
                }
            }
        }
}

/** The Book as a standing volume in grids, graphs and trees. Search rows keep the uniform host chrome. */
object BookItemPresentation : Authoring {
    val bookView =
        BookDefinition.presentation(roles = setOf(PresentationRole.ITEM)) {
            val accent = appearance.accent.asPresentationColor()
            val tags = bookTags()
            // The grid gives every item its whole cell; the volume keeps its size in the middle of it.
            align(PresentationAlignment.CENTER) {
                focusRing(accent) {
                    hoverLift {
                        stackedCard(accent = accent, width = 175.0, height = 250.0) {
                            column(cross = CrossAxisAlignment.STRETCH, spacing = Spacing(10.0)) {
                                fixed { align(PresentationAlignment.CENTER_START) { icon(appearance.icon, IconOptions(size = 28.0)) } }
                                // Takes the room in the middle, so that every title starts at the same height.
                                flexible(fit = FlexFit.TIGHT) {
                                    text(
                                        appearance.label,
                                        style =
                                            TextStyle(
                                                sizing = TextSizing.Exact(literal(15.0)),
                                                weight = FontWeight(700),
                                                lineHeight = 1.25,
                                            ),
                                        paragraph =
                                            textParagraph(
                                                maxLines = 4,
                                                overflow = PresentationTextOverflow.ELLIPSIS,
                                                softWrap = true,
                                            ),
                                    )
                                }
                                fixed { bookTagChips(tags, limit = 3) }
                            }
                        }
                    }
                }
            }
        }
}

private val UNTAGGED = Color(0xff9e9e9eu)

private fun BookPresentationScope.bookTags() = expressions.tags.map { this }.orElse(emptyListExpression())

/** The first [limit] tags of a Book by name, one below the other; nothing without tags. */
private fun Layout.bookTagChips(
    tags: Expr<List<Ref<BookTags.Book, Tag>>, Handled>,
    limit: Int,
) {
    repeated<Ref<BookTags.Book, Tag>, Ref<BookTags.Book, Tag>>(tags.take(literal(limit)).orElse(emptyListExpression())) {
        column(spacing = Spacing(4.0))
        val tag = item.resource
        showIf(tag.exists) {
            coverLabel(
                tag.fields.name.orIfBlank("Unnamed tag"),
                tag.fields.color
                    .orElse(literal(UNTAGGED))
                    .asPresentationColor(),
            )
        }
    }
}

/**
 * A paper label on a cover. It looks the same on every cover, so that it always reads well; only the dot has the
 * color of its [accent].
 */
private fun Layout.coverLabel(
    label: Expr<String, Handled>,
    accent: PresentationColor,
) {
    val round = PresentationRadius.Custom(literal(1000.0))
    container(
        ContainerStyle(
            background = brightnessColor(light = literalColor(Color(0xfff8f6fbu)), dark = literalColor(Color(0xffdcd9e4u))),
            foreground = literalColor(Color(0xff26232du)),
            radius = round,
        ),
    ) {
        padding(PresentationInsets(Spacing(7.0), Spacing(2.0), Spacing(8.0), Spacing(2.0))) {
            row(spacing = Spacing(5.0)) {
                fixed { container(ContainerStyle(background = accent, radius = round)) { size(width = 7.0, height = 7.0) {} } }
                flexible {
                    text(
                        value = label,
                        style = TextStyle(sizing = TextSizing.Exact(literal(12.0)), weight = FontWeight(500)),
                        paragraph = textParagraph(maxLines = 1, overflow = PresentationTextOverflow.ELLIPSIS),
                    )
                }
            }
        }
    }
}
