package com.typewritermc.library

import com.typewritermc.configuration.initialize
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.CONFIGURATION
import com.typewritermc.elements.INCOMING
import com.typewritermc.elements.whenItRuns
import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.accent
import com.typewritermc.expression.emptyListExpression
import com.typewritermc.expression.icon
import com.typewritermc.expression.literal
import com.typewritermc.expression.map
import com.typewritermc.expression.name
import com.typewritermc.expression.orElse
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.shortcuts.take
import com.typewritermc.expression.shortcuts.trim
import com.typewritermc.expression.size
import com.typewritermc.expression.target
import com.typewritermc.presentation.AppliedPresentation
import com.typewritermc.presentation.FontWeight
import com.typewritermc.presentation.IconOptions
import com.typewritermc.presentation.Layout
import com.typewritermc.presentation.Spacing
import com.typewritermc.presentation.TextSizing
import com.typewritermc.presentation.TextStyle
import com.typewritermc.presentation.adjusted
import com.typewritermc.presentation.asPresentationColor
import com.typewritermc.presentation.cardCount
import com.typewritermc.presentation.cardRibbon
import com.typewritermc.presentation.createResource
import com.typewritermc.presentation.hoverLift
import com.typewritermc.presentation.icon
import com.typewritermc.presentation.number
import com.typewritermc.presentation.paperLabel
import com.typewritermc.presentation.resource
import com.typewritermc.presentation.searchChip
import com.typewritermc.presentation.stackedCard
import com.typewritermc.presentation.textParagraph
import com.typewritermc.presentation.unfoldWhenPointedAt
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
import skirout.editor.v1.presentation.MainAxisAlignment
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
            reuse { initialize { Reuse.Once } }
        }
}

object BookInspectorPresentation : Authoring {
    val bookView =
        BookDefinition.presentation {
            val tagOptions = libraryTagCollectionSource()
            tabs {
                tab("book", literal("Book")) {
                    inspectorLayout {
                        section {
                            title {
                                label("Name")
                                textInput { onComplete { value.trim() } }
                            }
                            icon {
                                label("Icon")
                                polymorphicInput {
                                    form(
                                        AppliedPresentation(IconIconifyDefinition.use, CoreIconSdkProvider.iconIconifyView),
                                        literal("Icon library"),
                                    )
                                    form(
                                        AppliedPresentation(IconSvgDefinition.use, CoreIconSdkProvider),
                                        literal("SVG"),
                                    )
                                }
                            }
                            color {
                                label("Color")
                                colorInput { includeAlpha(false) }
                            }
                        }
                        section {
                            tags {
                                label("Tags")
                                collectionInput { items { linkInput(source = tagOptions) } }
                            }
                        }
                        tagInheritanceSection("effective-tags", "Tags that apply", tagOptions, expressions.tags.map { target })
                        section { whenItRuns(condition) }
                        section {
                            remainingFields {
                                exclude(library)
                                exclude(pages)
                                exclude(points)
                                exclude(reuse)
                            }
                        }
                    }
                }
                tab("imports", literal("Imports")) {
                    section { imports(using = ImportsSdkProvider) }
                }
                tab("reuse", literal("Reuse")) {
                    inspectorLayout {
                        section { reuse { label("Reuse") } }
                        slot(INCOMING)
                    }
                }
                tab("configuration", literal("Configuration")) { slot(CONFIGURATION) }
            }
        }
}

/** The Library: every Book as a card. */
object LibraryWorkspace : Authoring {
    val libraryView =
        LibraryDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            books {
                grid(itemExtent = 190.0, aspectRatio = 0.69, spacing = Spacing(16.0))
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
                hoverLift {
                    stackedCard(accent = accent, width = 175.0, height = 245.0, ribbons = { bookTagRibbons(tags, limit = 6) }) {
                        stack {
                            // Pressed into the cloth. Behind the title, which may need the room when text is large.
                            positioned(end = number(0.0), bottom = number(0.0)) {
                                icon(appearance.icon, IconOptions(size = 76.0, color = accent.adjusted(lightness = 0.12)))
                            }
                            positioned(top = number(0.0), start = number(0.0), end = number(0.0), bottom = number(0.0)) {
                                column(main = MainAxisAlignment.SPACE_BETWEEN, cross = CrossAxisAlignment.START, spacing = Spacing(8.0)) {
                                    fixed {
                                        row(cross = CrossAxisAlignment.START, spacing = Spacing(8.0)) {
                                            flexible(fit = FlexFit.TIGHT) { bookTitle(appearance.name) }
                                            fixed { cardCount(expressions.pages.size.orElse(literal(0))) }
                                        }
                                    }
                                    flexible { bookTagNames(tags) }
                                }
                            }
                        }
                    }
                }
            }
        }
}

private val UNTAGGED = Color(0xff9e9e9eu)

private fun Layout.bookTitle(title: Expr<String, Handled>) =
    text(
        title,
        style = TextStyle(sizing = TextSizing.Exact(literal(16.0)), weight = FontWeight(700), lineHeight = 1.25),
        paragraph = textParagraph(maxLines = 5, overflow = PresentationTextOverflow.ELLIPSIS, softWrap = true),
    )

private fun BookPresentationScope.bookTags() = expressions.tags.map { this }.orElse(emptyListExpression())

/** The first [limit] tags of a Book as ribbons between its pages; nothing without tags. */
private fun Layout.bookTagRibbons(
    tags: Expr<List<Ref<BookTags.Book, Tag>>, Handled>,
    limit: Int,
) {
    repeated<Ref<BookTags.Book, Tag>, Ref<BookTags.Book, Tag>>(tags.take(literal(limit)).orElse(emptyListExpression())) {
        clippedRow(spacing = Spacing(4.0))
        val tag = item.resource
        showIf(tag.exists) {
            cardRibbon(
                tag.fields.color
                    .orElse(literal(UNTAGGED))
                    .asPresentationColor(),
            )
        }
    }
}

/** The names of the ribbons, for who points at the Book. */
private fun Layout.bookTagNames(tags: Expr<List<Ref<BookTags.Book, Tag>>, Handled>) =
    unfoldWhenPointedAt {
        repeated<Ref<BookTags.Book, Tag>, Ref<BookTags.Book, Tag>>(tags) {
            foldingWrap(spacing = Spacing(3.0), lineSpacing = Spacing(2.0))
            val tag = item.resource
            showIf(tag.exists) {
                paperLabel(
                    tag.fields.name.orIfBlank("Unnamed tag"),
                    tag.fields.color
                        .orElse(literal(UNTAGGED))
                        .asPresentationColor(),
                )
            }
        }
    }
