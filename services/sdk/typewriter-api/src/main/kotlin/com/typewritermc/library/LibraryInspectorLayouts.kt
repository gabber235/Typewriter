package com.typewritermc.library

import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.emptyListExpression
import com.typewritermc.expression.literal
import com.typewritermc.expression.map
import com.typewritermc.expression.orElse
import com.typewritermc.expression.shortcuts.gt
import com.typewritermc.expression.shortcuts.orIfBlank
import com.typewritermc.expression.size
import com.typewritermc.expression.target
import com.typewritermc.presentation.AxisLayout
import com.typewritermc.presentation.CollectionSource
import com.typewritermc.presentation.ContainerStyle
import com.typewritermc.presentation.GraphNodeScope
import com.typewritermc.presentation.IconOptions
import com.typewritermc.presentation.Layout
import com.typewritermc.presentation.PresentationBorder
import com.typewritermc.presentation.PresentationInput
import com.typewritermc.presentation.PresentationInsets
import com.typewritermc.presentation.Spacing
import com.typewritermc.presentation.asPresentationColor
import com.typewritermc.presentation.projectedCollectionSource
import com.typewritermc.presentation.textParagraph
import com.typewritermc.presentation.withAlpha
import com.typewritermc.types.Color
import com.typewritermc.types.ResourceId
import skirout.editor.v1.presentation.CrossAxisAlignment

internal fun Layout.inspectorSection(
    id: String,
    title: String,
    input: PresentationInput<*, *>? = null,
    content: Layout.() -> Unit,
) {
    section {
        node(
            id = id,
            header = {
                title(literal(title))
                input?.let { diagnostics(it) }
            },
            body = content,
        )
    }
}

internal fun Layout.inspectorLayout(content: AxisLayout.() -> Unit) {
    column(
        spacing = Spacing(12.0),
        cross = CrossAxisAlignment.STRETCH,
        body = content,
    )
}

internal fun libraryTagCollectionSource(): CollectionSource<TagCollectionRow, ResourceId> =
    coreTagCollectionProjection().projectedCollectionSource {
        selectability(expressions.selectable.orElse(literal(false)))
        relations(
            "parents",
            expressions.parents
                .map { target }
                .orElse(emptyListExpression()),
        )
    }

/** Shares the inspector inheritance view while collection traversal remains renderer owned. */
internal fun Layout.tagInheritanceSection(
    id: String,
    title: String,
    source: CollectionSource<TagCollectionRow, ResourceId>,
    roots: Expr<List<ResourceId>, com.typewritermc.expression.MayBeMissing>,
) {
    showIf((roots.size gt 0).orElse(literal(true))) {
        inspectorSection(id, title) {
            collectionGraph(source) {
                roots(roots)
                relation("parents")
                rootSequence { column(spacing = Spacing(4.0), cross = CrossAxisAlignment.STRETCH) }
                childrenSequence { column(cross = CrossAxisAlignment.STRETCH) }
                node { tagInheritanceNode() }
            }
        }
    }
}

/** A tag on a line of its own, and below it what it is a kind of, along a line that leads back to it. */
private fun GraphNodeScope<TagCollectionRow>.tagInheritanceNode() {
    val tag = TagCollectionRowExpressionsFactory.create(row)
    val accent = tag.color.orElse(literal(Color(0xff9e9e9eu))).asPresentationColor()
    column(cross = CrossAxisAlignment.STRETCH) {
        padding(PresentationInsets(start = Spacing.NONE, top = Spacing(5.0), end = Spacing.NONE, bottom = Spacing(5.0))) {
            row(spacing = Spacing(8.0), cross = CrossAxisAlignment.CENTER) {
                icon(literal("material-symbols:label"), IconOptions(size = 18.0, color = accent))
                flexible { text(tag.name.orIfBlank("Unnamed tag"), paragraph = textParagraph(softWrap = true)) }
            }
        }
        showIf(children.size.orElse(literal(0)) gt 0) {
            // The line starts below the middle of the icon.
            padding(PresentationInsets(start = Spacing(8.0), top = Spacing.NONE, end = Spacing.NONE, bottom = Spacing.NONE)) {
                container(ContainerStyle(border = PresentationBorder.Sides(start = PresentationBorder.Side(width = 2.0, color = accent.withAlpha(0.45))))) {
                    padding(PresentationInsets(start = Spacing(14.0), top = Spacing.NONE, end = Spacing.NONE, bottom = Spacing.NONE)) {
                        descendants()
                    }
                }
            }
        }
    }
}

internal fun Layout.librarySubjectLayout(
    label: Expr<String, Handled>,
    leadingContent: Layout.() -> Unit,
) {
    adaptiveLeading {
        leading(leadingContent)
        center { text(label) }
        padding(PresentationInsets.all(Spacing(8.0)))
        compactPadding(PresentationInsets.all(Spacing(4.0)))
        gap(Spacing(12.0))
        minimumCenterWidth(80.0)
    }
}
