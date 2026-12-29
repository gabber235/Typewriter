package com.typewritermc.elements

import com.typewritermc.expression.literal
import com.typewritermc.presentation.ContainerStyle
import com.typewritermc.presentation.DisplayDelay
import com.typewritermc.presentation.FontWeight
import com.typewritermc.presentation.Layout
import com.typewritermc.presentation.PresentationColor
import com.typewritermc.presentation.PresentationInsets
import com.typewritermc.presentation.PresentationRadius
import com.typewritermc.presentation.PresentationShadow
import com.typewritermc.presentation.Spacing
import com.typewritermc.presentation.TextSizing
import com.typewritermc.presentation.TextStyle
import com.typewritermc.presentation.ambientBackground
import com.typewritermc.presentation.brightnessColor
import com.typewritermc.presentation.literalColor
import com.typewritermc.presentation.on
import com.typewritermc.presentation.over
import com.typewritermc.presentation.stateColor
import com.typewritermc.presentation.stateTransition
import com.typewritermc.presentation.themeColor
import com.typewritermc.presentation.transition
import com.typewritermc.presentation.withAlpha
import com.typewritermc.types.Color
import skirout.editor.v1.presentation.PresentationContainerShape
import skirout.editor.v1.presentation.PresentationInteractionState.HOVERED
import skirout.editor.v1.presentation.PresentationInteractionState.SELECTED
import skirout.editor.v1.presentation.PresentationThemeColor.ON_SURFACE

/** A soft ground in [accent] for a [com.typewritermc.authoring.Carrier], behind what lies on it. */
fun Layout.tintedGround(
    accent: PresentationColor,
    body: Layout.() -> Unit,
) {
    val tint =
        stateColor(brightnessColor(light = accent.withAlpha(0.13), dark = accent.withAlpha(0.15))) {
            whenAll(SELECTED, color = accent.withAlpha(0.24))
            whenAll(HOVERED, color = accent.withAlpha(0.18))
        }
    container(
        ContainerStyle(
            background = tint,
            foreground = tint.on(),
            radius = PresentationRadius.Custom(literal(22.0)),
            transition = stateTransition(transition(DisplayDelay(160))),
        ),
    ) {
        padding(PresentationInsets(start = Spacing(18.0), top = Spacing(12.0), end = Spacing(18.0), bottom = Spacing(12.0)), body)
    }
}

/** A pale sheet of paper in [accent] for words a person wrote. Longer than the sheet, they scroll on it. */
fun Layout.paperSheet(
    accent: PresentationColor,
    body: Layout.() -> Unit,
) {
    container(
        ContainerStyle(
            background = brightnessColor(light = accent.withAlpha(0.22), dark = accent.withAlpha(0.17)).over(ambientBackground()),
            foreground = themeColor(ON_SURFACE),
            shape = PresentationContainerShape.SHEET,
            shadows = listOf(PresentationShadow(color = literalColor(Color(0x1a000000u)), blur = 6.0, offsetY = 1.5)),
        ),
    ) {
        padding(PresentationInsets(start = Spacing(14.0), top = Spacing(10.0), end = Spacing(14.0), bottom = Spacing(10.0)), body)
    }
}

/** How the title on a [tintedGround] is written, both while it is read and while somebody changes it. */
val groundTitle = TextStyle(sizing = TextSizing.Exact(literal(15.0)), weight = FontWeight(650), lineHeight = 1.3)

/** How words on a [paperSheet] are written, both while they are read and while somebody changes them. */
val sheetWords = TextStyle(sizing = TextSizing.Exact(literal(14.0)), lineHeight = 1.45)
