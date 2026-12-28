package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.refuse
import com.typewritermc.engine.minecraft.player.CanSwitchServer
import com.typewritermc.engine.minecraft.player.ServerName
import com.typewritermc.engine.minecraft.player.SwitchResult
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.formula.EntryInput
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/**
 * Asks the proxy to send the player to [server], and goes on as soon as it was asked. That is a request and no proof that
 * they arrive. The switch itself is refused only when the proxy was never asked. Changes come after the request, so ones
 * that are refused go on through the refused links while the player may still be moved. Check a price in an entry before it.
 */
@TypewriterType(id = "21ed3c4884c348699a2fb19195e3c982")
@TypewriterDisplay(
    name = "Switch Server Action",
    description =
        "Asks to send the player to another server of the network, and goes on at once, before they arrive. What comes " +
            "after it stops when the player leaves this server.",
    icon = "fluent:server-link-16-filled",
    color = Color.Hex.RED,
)
class SwitchServerActionEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<EntryInput> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    val server: Var<ServerName, InteractionContext>,
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

@Rule
suspend fun Triggered<SwitchServerActionEntry>.switch(player: CanSwitchServer) =
    when (val result = player.switchTo(server())) {
        SwitchResult.Requested -> complete()
        is SwitchResult.Refused -> refuse(result.message)
    }
