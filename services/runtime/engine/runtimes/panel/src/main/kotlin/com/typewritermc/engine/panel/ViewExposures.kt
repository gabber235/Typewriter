package com.typewritermc.engine.panel

import com.typewritermc.engine.delivery.allPermit
import com.typewritermc.engine.delivery.toWire
import com.typewritermc.engine.evidence.toLane
import com.typewritermc.engine.observation.LiveQuery
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.ExposedLive
import com.typewritermc.events.ExposedPick
import com.typewritermc.events.Origin
import com.typewritermc.evidence.EvidenceLane
import com.typewritermc.identity.EngineId
import com.typewritermc.live.Live
import com.typewritermc.live.LiveShape
import com.typewritermc.stored.StoredCodec
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.view.ViewRefusal
import skirout.editor.v1.view.WatchViewRequest
import skirout.editor.v1.view.WatchedValues
import kotlin.reflect.KClass

/** The live values and events this engine's parts open to panel views, and to whom. The request of a tab adds none. */
class ViewExposures(
    private val codec: StoredCodec,
    live: List<ExposedLive<*>>,
    picks: List<ExposedPick<*>>,
    shapes: List<LiveShape<*>>,
) {
    private val live: Map<KClass<*>, List<ExposedLive<*>>> = live.groupBy { it.live }
    private val picks: Map<KClass<*>, List<ExposedPick<*>>> = picks.groupBy { it.event }
    private val shapes = shapes.associateBy { it.type.classifier }

    /** What a view watches, or why [viewer] may not. */
    internal suspend fun admit(
        request: WatchViewRequest.Action.Open,
        viewer: Origin,
    ): Admitted {
        val ids = request.values.map { it.id } + request.evidence.map { it.id }
        if (ids.any { it.isBlank() || it.length > 128 } || ids.size != ids.distinct().size) {
            return Admitted.Refused(invalid("Each watch needs its own id of at most 128 characters."))
        }
        val watches =
            request.values.map { asked ->
                val kind = classOf(asked.type)?.takeIf(live::containsKey) ?: return Admitted.Refused(notPermitted(asked.type))
                val query = asked.query(kind) ?: return Admitted.Refused(invalid("A watched value names a key its type does not have."))
                WatchedLive(asked.id, asked.type, kind, query)
            }
        val kinds =
            request.events.distinct().map { type ->
                PickedEvent(type, classOf(type)?.takeIf(picks::containsKey) ?: return Admitted.Refused(notPermitted(type)))
            }
        val evidence =
            request.evidence.map { asked ->
                val lane = asked.lane.toLane() ?: return Admitted.Refused(invalid("Unknown evidence lane."))
                if (asked.engine.value.isBlank()) return Admitted.Refused(invalid("An evidence watch needs an engine."))
                EvidenceHint(asked.id, lane, EngineId(asked.engine.value))
            }
        val admitted = Admitted.Watches(watches, kinds, evidence)
        return refusalOf(admitted, viewer)?.let(Admitted::Refused) ?: admitted
    }

    /** Asks again whether [viewer] may have everything [admitted] watches. Null while they may. */
    internal suspend fun refusalOf(
        admitted: Admitted.Watches,
        viewer: Origin,
    ): ViewRefusal? =
        admitted.values.firstOrNull { !permits(it, viewer) }?.let { notPermitted(it.type) }
            ?: admitted.events.firstOrNull { !permits(it, viewer) }?.let { notPermitted(it.type) }

    internal suspend fun permits(
        picked: PickedEvent,
        viewer: Origin,
    ): Boolean = picks.getValue(picked.event).allPermit(picked.event.simpleName) { it.permits(viewer) }

    private suspend fun permits(
        watched: WatchedLive,
        viewer: Origin,
    ): Boolean = live.getValue(watched.live).allPermit(watched.live.simpleName) { it.permits(viewer, watched.query.bound) }

    private fun classOf(type: TypeDefinitionId): KClass<*>? = runCatching { codec.classOf(type) }.getOrNull()

    /** Null when a bound field is no key of [kind] or no identity this engine can read. */
    private fun WatchedValues.query(kind: KClass<*>): LiveQuery<Live>? {
        val shape = shapes[kind] ?: return null
        val keys = shape.inputs.mapTo(HashSet()) { it.name }
        if (bound.any { it.name !in keys }) return null
        return runCatching { LiveQuery<Live>(shape.declaration, bound.associate { it.name to codec.identity(it.value) }) }.getOrNull()
    }
}

internal sealed interface Admitted {
    data class Watches(
        val values: List<WatchedLive>,
        val events: List<PickedEvent>,
        val evidence: List<EvidenceHint>,
    ) : Admitted

    data class Refused(
        val refusal: ViewRefusal,
    ) : Admitted
}

/** The lane a pane wants to follow. Only the gateway can supply its current inspection key. */
internal data class EvidenceHint(
    val id: String,
    val lane: EvidenceLane,
    val engine: EngineId,
)

/** The live values a view shows under [id]. */
internal data class WatchedLive(
    val id: String,
    val type: TypeDefinitionId,
    val live: KClass<*>,
    val query: LiveQuery<Live>,
)

/** An event a view hears about the player it follows. */
internal class PickedEvent(
    val type: TypeDefinitionId,
    event: KClass<*>,
) {
    @Suppress("UNCHECKED_CAST")
    val event: KClass<out Event> = event as KClass<out Event>
}

internal fun notPermitted(type: TypeDefinitionId): ViewRefusal = ViewRefusal.NotPermittedWrapper(type)

internal fun invalid(message: String): ViewRefusal = ViewRefusal.InvalidWrapper(EventReason("invalid_request", message).toWire())
