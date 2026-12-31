package com.typewritermc.extensions.basic.entries.sequence.actions

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.discovery.Authoring
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.completeForEach
import com.typewritermc.engine.events.runsForPlayer
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.GoesOnForPlayers
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.events.Triggered
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.PageElements
import com.typewritermc.presentation.about
import com.typewritermc.presentation.formulaSource
import com.typewritermc.presentation.summary
import com.typewritermc.stored.Changes
import com.typewritermc.types.Color
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

/** Goes on once for each player of [who], who is the `protagonist` of all that follows on that way. */
@TypewriterType(id = "01a3f1d2-6c0e-7a51-9b37-52c8e4d70b16")
@TypewriterDisplay(
    name = "Continue For Each Member",
    description =
        "Goes on once for each player in a list, such as the members of a party. Each way is about its own player, on the " +
            "server that player is on. Players who are offline are passed over. The changes are made once, before that.",
    icon = "mdi:account-group",
    color = Color.Hex.PINK,
)
class ContinueForEachMemberEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val inputs: List<Parameter> = emptyList(),
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val who: Var<List<Protagonist>, InteractionContext> = Var.Value(emptyList()),
    override val triggers: List<Link> = emptyList(),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry,
    GoesOnForPlayers

@Rule
suspend fun Triggered<ContinueForEachMemberEntry>.goOnForEach() = completeForEach(who())

/** Each way has a player of its own. The changes are made once for all of them, so they read none of those players. */
@TypewriterDynamicProvider
object ContinueForEachMemberChains : DynamicProvider {
    override fun Dynamics.register() {
        runsForPlayer(ContinueForEachMemberEntryFields.triggers)
        afterChanges(ContinueForEachMemberEntryFields.triggers)
    }
}

object ContinueForEachMemberEntryAbout : Authoring {
    val about = ContinueForEachMemberEntryDefinition.about { summary(who.input.formulaSource()) }
}
