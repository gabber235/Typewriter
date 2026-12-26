package com.typewritermc.engine.paper.text

import net.kyori.adventure.text.BlockNBTComponent
import net.kyori.adventure.text.Component
import net.kyori.adventure.text.EntityNBTComponent
import net.kyori.adventure.text.SelectorComponent
import net.kyori.adventure.text.StorageNBTComponent
import net.kyori.adventure.text.TextComponent
import net.kyori.adventure.text.TranslatableComponent
import net.kyori.adventure.text.event.HoverEvent
import net.kyori.adventure.text.format.NamedTextColor
import net.kyori.adventure.text.format.Style
import net.kyori.adventure.text.format.TextColor

// The game can build one text in many ways: nested or flat, in one piece or in many, with a colour by name or by number.
// Two components mean the same when their meaning is equal.

/** The one component every component that shows the same as this has as its meaning. */
internal fun Component.meaning(): Component {
    val runs = runs()
    return runs.singleOrNull() ?: Component.textOfChildren(*runs.toTypedArray())
}

/** What this component shows from left to right: parts without children, each with all it inherits in its own style. */
internal fun Component.runs(): List<Component> {
    val runs = mutableListOf<Component>()
    collectRuns(Style.empty(), runs)
    return runs
}

private fun Component.collectRuns(
    inherited: Style,
    into: MutableList<Component>,
) {
    val style = style().merge(inherited, Style.Merge.Strategy.IF_ABSENT_ON_TARGET)
    if (this is TextComponent) {
        val own = style.plain()
        val last = into.lastOrNull()
        if (last is TextComponent && content().isNotEmpty() && last.style() == own) {
            into[into.lastIndex] = Component.text(last.content() + content(), own)
        } else if (content().isNotEmpty()) {
            into += Component.text(content(), own)
        }
    } else {
        into += children(emptyList()).withPlainParts().style(style.plain())
    }
    for (child in children()) child.collectRuns(style, into)
}

/** This component with the components it holds beside its children as their meaning. */
private fun Component.withPlainParts(): Component =
    when (this) {
        // The game shows a number or a boolean as the text it is.
        is TranslatableComponent -> arguments(arguments().map { it.asComponent().meaning() })

        is SelectorComponent -> separator(separator()?.meaning())

        // Each kind by itself: the type they share has other type parameters in Adventure 4 than in 5.
        is BlockNBTComponent -> separator(separator()?.meaning())

        is EntityNBTComponent -> separator(separator()?.meaning())

        is StorageNBTComponent -> separator(separator()?.meaning())

        else -> this
    }

private fun Style.plain(): Style = color(color()?.named()).hoverEvent(hoverEvent()?.plain())

private fun HoverEvent<*>.plain(): HoverEvent<*> =
    when (val shown = value()) {
        is Component -> HoverEvent.showText(shown.meaning())
        is HoverEvent.ShowEntity -> HoverEvent.showEntity(shown.name(shown.name()?.meaning()))
        else -> this
    }

private fun TextColor.named(): TextColor = NamedTextColor.namedColor(value()) ?: TextColor.color(value())

/** This component in the shape it has, with its colours by name and nothing written twice. */
internal fun Component.tidied(): Component = tidiedParts().compact()

private fun Component.tidiedParts(): Component = style(style().plain()).children(children().map { it.tidiedParts() })
