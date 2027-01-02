package com.typewritermc.elements

import com.typewritermc.authoring.Carrier
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.library.GraphPage
import com.typewritermc.library.PageElements
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** Something a person wrote on a page for the others who work on it. [text] is markdown. */
@TypewriterType(id = "921471b1c5529aa4b8778f80c8203fa1")
@TypewriterDisplay(
    name = "Note",
    description = "Leave a message for others who edit this page.",
    icon = "material-symbols:sticky-note-2",
    color = "#FFC107",
)
data class Note(
    override val page: Ref<PageElements.Element, GraphPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val text: String = "",
    val color: Color = Color(0xffffc107u),
) : Annotation

/** A tinted ground with its [name] as title. What lies on it moves along with it. */
@TypewriterType(id = "830541da2c6de4611eaf03a6839d31c8")
@TypewriterDisplay(
    name = "Area",
    description = "Groups cards on a coloured background. Move the area to move the cards with it.",
    icon = "material-symbols:select-all",
    color = "#2196F3",
)
data class Area(
    override val page: Ref<PageElements.Element, GraphPage>,
    override val placement: GraphPlacement,
    override val name: String = "",
    val color: Color = Color(0xff2196f3u),
) : Annotation,
    Carrier
