package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.dsl.TypewriterDsl
import com.typewritermc.expression.Expr
import com.typewritermc.expression.ExpressionFactory
import com.typewritermc.expression.Handled
import com.typewritermc.expression.MissingPolicy
import com.typewritermc.live.Live
import com.typewritermc.types.ResourceId
import com.typewritermc.types.ResourceIdDefinition
import com.typewritermc.types.template
import skirout.editor.v1.action.ResourceNavigationMode
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.presentation.PickReaction as WirePickReaction

/**
 * Names one live value a presentation shows, with an expression for every key. Code generation makes an overload of the
 * key function for it, such as `HealthKey(player = target)`, so Kotlin requires every key with its type. A key may be
 * missing, such as a player nobody chose yet. It permits nothing: only an exposed value is shown, and only to a user it
 * permits.
 */
class LiveValueKey<T : Live, Scope : Any>
    @GeneratedSdkApi
    constructor(
        val type: TypeDefinitionId,
        val keys: Map<String, Expr<*, MissingPolicy>>,
        internal val expressions: ExpressionFactory<Scope>,
    )

/**
 * Names every live value of a type a presentation shows, or those that have the given [keys]. Code generation makes a
 * function for it, such as `HealthAll()`. A key that is left out selects any value, and one that is given but missing
 * selects nothing.
 */
class LiveValuesKey<T : Live, Scope : Any>
    @GeneratedSdkApi
    constructor(
        val type: TypeDefinitionId,
        val keys: Map<String, Expr<*, MissingPolicy>>,
        internal val expressions: ExpressionFactory<Scope>,
    )

/** An event a player can cause in the game for a pane that follows them. Every concrete event's definition is one. */
interface PickableEvent<Scope : Any> {
    val definition: TypeDefinition

    val eventExpressions: ExpressionFactory<Scope>
}

/** Shows what the engines know now, and reacts to what a followed player picks, while the pane is mounted. */
interface PresentationLive {
    /** Shows the newest value of [key]. */
    fun <T : Live, Scope : Any> watch(
        key: LiveValueKey<T, Scope>,
        states: LiveStates<Scope>.() -> Unit,
    )

    /** Shows all values of [keys]. */
    fun <T : Live, Scope : Any> watch(
        keys: LiveValuesKey<T, Scope>,
        states: LiveListStates<T, Scope>.() -> Unit,
    )

    /**
     * Lets the user follow the chosen player from this pane, and reacts to what that player picks. The player accepts
     * it in the game first. One pane of a tab follows at a time.
     */
    fun picks(handlers: PicksScope.() -> Unit)
}

/** What a watch shows in each state. [present] and [absent] are required, the others have a plain default. */
@TypewriterDsl
interface LiveStates<Value> {
    fun present(body: Layout.(Value) -> Unit)

    /** The engines answered that there is no value. */
    fun absent(body: Layout.() -> Unit)

    fun loading(body: Layout.() -> Unit)

    /** The value is not known, for a reason the user can read: no player is chosen or no server answers. */
    fun unavailable(body: Layout.(reason: Expr<String, Handled>) -> Unit)
}

interface LiveListStates<T : Live, Scope : Any> : LiveStates<Expr<List<T>, Handled>> {
    /** Repeats [body] for each value, in place of [present]. */
    fun each(body: Layout.(Scope) -> Unit)
}

@TypewriterDsl
interface PicksScope {
    /** Runs [reaction] once for each [event] the followed player causes. */
    fun <Scope : Any> on(
        event: PickableEvent<Scope>,
        reaction: PickReactions.(Scope) -> PickReaction,
    )
}

/** What an incoming pick may do. It cannot edit, run a command or send an event: that takes an act of the user. */
@TypewriterDsl
class PickReactions internal constructor() {
    /** Opens, reveals, or selects and focuses the resource. Nothing happens while [resource] is missing. */
    fun navigate(
        resource: Expr<ResourceId, MissingPolicy>,
        mode: ResourceNavigationMode = ResourceNavigationMode.OPEN,
    ): PickReaction =
        PickReaction { state ->
            state.actionContext()
            WirePickReaction.createNavigate(
                resource = state.lower(resource, ResourceIdDefinition.id.template(), mayBeMissing = true),
                mode = mode,
            )
        }

    /** Tells the user [message]. */
    fun notify(message: Expr<String, MissingPolicy>): PickReaction =
        PickReaction { state -> WirePickReaction.NotifyWrapper(state.lower(message, TEXT_SLOT, mayBeMissing = true)) }
}

class PickReaction internal constructor(
    internal val lower: (PresentationBuildState) -> WirePickReaction,
)
