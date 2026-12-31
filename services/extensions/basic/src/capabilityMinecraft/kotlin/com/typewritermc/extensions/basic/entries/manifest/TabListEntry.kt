package com.typewritermc.extensions.basic.entries.manifest

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.minecraft.player.HasTabList
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.minecraft.text.text
import com.typewritermc.engine.overrides.ShownEntry
import com.typewritermc.engine.pages.ManifestPage
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.live.Shown
import com.typewritermc.live.ShownFields
import com.typewritermc.presentation.about
import com.typewritermc.presentation.summary
import com.typewritermc.presentation.written
import com.typewritermc.stored.Added
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Removed
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** Shows [header] above the list of players and [footer] below it, to each player [during] holds for. */
@TypewriterType(id = "2f0e87ecd6f04d73a85b48c6156cd9bf")
@TypewriterDisplay(
    name = "Tab List",
    description = "Shows a text above and below the list of players.",
    icon = "mdi:format-list-text",
    color = Color.Hex.BLUE,
)
data class TabListEntry(
    override val page: Ref<PageElements.Element, ManifestPage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val during: Var<Boolean, InteractionContext> = Var.Value(true),
    val header: Var<RichText, InteractionContext> = Var.Value(RichText("")),
    val footer: Var<RichText, InteractionContext> = Var.Value(RichText("")),
) : ShownEntry

@Rule
suspend fun Added<Shown<TabListEntry, ShownFields>>.show(player: HasTabList) = player.show(value.value)

@Rule
suspend fun Changed<Shown<TabListEntry, ShownFields>>.show(player: HasTabList) = player.show(new.value)

@Rule
suspend fun Removed<Shown<TabListEntry, ShownFields>>.show(player: HasTabList) = player.showTabList(RichText(""), RichText(""))

private suspend fun HasTabList.show(fields: ShownFields) = showTabList(fields[TabListEntryFields.header], fields[TabListEntryFields.footer])

object TabListEntryAbout : Authoring {
    val about = TabListEntryDefinition.about { summary(header.input.written { it.text }) }
}
