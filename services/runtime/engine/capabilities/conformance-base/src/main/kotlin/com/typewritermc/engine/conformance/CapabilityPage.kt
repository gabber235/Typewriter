package com.typewritermc.engine.conformance

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.HierarchyPath
import com.typewritermc.discovery.Authoring
import com.typewritermc.elements.Element
import com.typewritermc.library.Book
import com.typewritermc.library.BookPages
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.presentation.GraphDirection

/**
 * Defines the element role exported by the conformance capability.
 *
 * Its generated page demonstrates that capability supplied abstract roles remain discoverable through engine
 * composition.
 */
interface CapabilityElement : Element {
    override val page: Ref<PageElements.Element, CapabilityPage>
    override val placement: GraphPlacement
}

/** Concrete Page accepting the capability supplied element role. */
@TypewriterType(id = "019d3a87002070008000000000000020")
@TypewriterDisplay(name = "Capability", icon = "material-symbols:extension", color = "#607D8B")
data class CapabilityPage(
    override val book: Ref<BookPages.Page, Book>,
    override val name: String = "",
    override val chapter: HierarchyPath = HierarchyPath.Root,
    override val priority: Int = 0,
    override val elements: List<Ref<PageElements.Page, CapabilityElement>> = emptyList(),
) : Page

object CapabilityPageEditor : Authoring {
    val capabilityPageView =
        CapabilityPageDefinition.presentation(roles = setOf(PresentationRole.WORKSPACE)) {
            elements { graph(GraphDirection.LEFT_TO_RIGHT) }
        }
}
