package com.typewritermc.engine.views

import com.typewritermc.engine.live.ComputedLive
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.EngineStoredReads
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.events.ActionRequest
import com.typewritermc.events.Event
import com.typewritermc.events.EventSubject
import com.typewritermc.events.ExposedEvent
import com.typewritermc.events.ExposedLive
import com.typewritermc.events.Origin
import com.typewritermc.events.Rule
import com.typewritermc.events.RuleAnswer
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Identity
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.stored.Because
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Key
import com.typewritermc.stored.Stored
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.WriteContext
import com.typewritermc.stored.ensure
import com.typewritermc.types.TypewriterType

/**
 * The [target] that the panel user [user] last chose to act on, remembered for their other tabs and devices. It is only a
 * preference: it names no connection, and gives no permission, invitation or follow.
 */
@TypewriterType(id = "e425b7ba26614cef9a11cf791b2467af")
data class ChosenTarget(
    @Key val user: Protagonist,
    val target: Protagonist,
) : Stored

/** The [ChosenTarget] of [user] as a panel tab of that user reads it. It has no value while nobody is remembered. */
@TypewriterType(id = "e7af340e489e43a9bbd534dae14e693e")
data class RememberedTarget(
    @Key val user: Protagonist,
    val target: Protagonist,
) : Live

/** The panel user [user] chose [target] in a tab, or nobody anymore. */
@TypewriterType(id = "9c795e6723af4af8a3f3b3113fecfeb6")
data class ChooseTarget(
    @property:EventSubject val user: Protagonist,
    val target: Protagonist?,
) : Event

@Transaction
context(tx: WriteContext)
fun rememberTarget(
    user: Protagonist,
    target: Protagonist?,
) {
    if (target == null) tx.clear(chosenTarget(user)) else tx.set(chosenTarget(user), ChosenTarget(user, target))
}

@Rule
suspend fun ChooseTarget.remember() {
    val decision = RememberTarget(user, target).ensure()
    check(decision == Committed) { "The choice was not saved: $decision" }
}

/** Reads the stored choice of the one user somebody asks for. */
class RememberedTargets : ComputedLive<RememberedTarget> {
    override val declaration: String = RememberedTargetLiveShape().declaration

    override fun query(key: LiveKey<RememberedTarget>): Query<EngineState, LiveAnswer<RememberedTarget>> =
        TargetOf(key.identities.getValue(RememberedTarget::user.name) as Protagonist)
}

private data class TargetOf(
    val user: Protagonist,
) : Query<EngineState, LiveAnswer<RememberedTarget>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): LiveAnswer<RememberedTarget> =
        when (val row = EngineStoredReads(reads).peek(chosenTarget(user).place)) {
            is RuleAnswer.Pending -> {
                throw NotLoaded("The target $user chose")
            }

            is RuleAnswer.Ready -> {
                val chosen = row.value as ChosenTarget?
                if (chosen == null) LiveAnswer.Absent(Because.Value) else LiveAnswer.Present(RememberedTarget(user, chosen.target))
            }
        }
}

/** Lets a panel user read their own choice and nobody else's, so a request has to name exactly them. */
class OwnRememberedTarget : ExposedLive<RememberedTarget> {
    override val live = RememberedTarget::class

    override suspend fun permits(
        viewer: Origin,
        bound: Map<String, Identity>,
    ): Boolean = viewer.principal.kind == PrincipalId.USER && bound == mapOf(RememberedTarget::user.name to Protagonist(viewer.principal))
}

/** Lets a panel user change their own choice and nobody else's. */
class OwnChosenTarget : ExposedEvent<ChooseTarget> {
    override val event = ChooseTarget::class

    override suspend fun permits(
        event: ChooseTarget,
        request: ActionRequest,
    ): Boolean = request.origin.principal.let { it.kind == PrincipalId.USER && event.user == Protagonist(it) }
}
