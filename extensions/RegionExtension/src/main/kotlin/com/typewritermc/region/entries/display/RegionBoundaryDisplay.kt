package com.typewritermc.region.entries.display

import com.typewritermc.engine.paper.entry.entries.AudienceDisplay
import com.typewritermc.engine.paper.entry.entries.TickableDisplay
import com.typewritermc.region.RegionEngine
import com.typewritermc.region.content.RegionEditRegistry
import com.typewritermc.region.data.RegionData
import com.typewritermc.region.data.ResolvedTransform
import com.typewritermc.region.data.isCarried
import com.typewritermc.region.handler.LazyInsideQueryHandler
import com.typewritermc.region.tracker.RegionTracker
import org.bukkit.entity.Player
import org.koin.java.KoinJavaComponent
import java.util.*
import java.util.concurrent.ConcurrentHashMap

/** One tracker as one viewer sees it, the key for what a display keeps per viewer and instance. */
internal data class ViewerInstance(val viewerId: UUID, val tracker: RegionTracker)

internal fun <T> MutableMap<ViewerInstance, T>.removeViewer(viewerId: UUID): List<T> {
    val removed = ArrayList<T>()
    val iterator = entries.iterator()
    while (iterator.hasNext()) {
        val entry = iterator.next()
        if (entry.key.viewerId != viewerId) continue
        removed.add(entry.value)
        iterator.remove()
    }
    return removed
}

/**
 * Shared base for the region boundary [AudienceDisplay]s. Each audience player holds an
 * observation on the region's tracker, so [tick] reads the tracker's cached transform
 * instead of resolving again variables per player per tick. The engine keeps the cached
 * transform fresh for dynamic regions.
 *
 * A carried region has no observation to hold, because the engine owns its instances. [tick]
 * reads every instance within the player's render area then, the player's own included, and
 * renders each one.
 * What a subclass keeps per player must be keyed by [ViewerInstance], so instances do not
 * overwrite each other.
 *
 * While a player edits the region in a content mode, the display is suppressed for them
 * and its artifacts are cleaned up, so the editor's preview is the only boundary they see.
 * Rendering resumes when the editor closes.
 *
 * Subclasses clean up their per player artifacts in [onDisplayPlayerRemoved] and the artifacts
 * of one instance in [onInstanceRemoved].
 */
abstract class RegionBoundaryDisplay(
    protected val region: RegionData,
    private val area: BoundaryRenderArea,
    private val entryId: String?,
) : AudienceDisplay(), TickableDisplay {
    protected val engine: RegionEngine by KoinJavaComponent.inject(RegionEngine::class.java)
    private val editRegistry: RegionEditRegistry by KoinJavaComponent.inject(RegionEditRegistry::class.java)
    private val subscriptions = ConcurrentHashMap<UUID, RegionEngine.Subscription>()
    private val shown = ConcurrentHashMap<UUID, Set<RegionTracker>>()

    final override fun onPlayerAdd(player: Player) {
        engine.observe(region, player, LazyInsideQueryHandler(this, player.uniqueId))
            ?.also { subscriptions[player.uniqueId] = it }
    }

    final override fun onPlayerRemove(player: Player) {
        subscriptions.remove(player.uniqueId)?.cancel()
        shown.remove(player.uniqueId)
        onDisplayPlayerRemoved(player)
    }

    /**
     * Called after the player's region observation is cancelled, so subclasses can restore
     * fake blocks or dispose fake entities. Must be idempotent; suppression during content
     * mode editing and an unresolved placement call it every tick.
     */
    protected open fun onDisplayPlayerRemoved(player: Player) {}

    /**
     * Called when what was drawn for [tracker] has to go while the player stays: the instance
     * is gone, or its placement stopped resolving, or it is in another world. Must be
     * idempotent for the same reasons as [onDisplayPlayerRemoved].
     */
    protected open fun onInstanceRemoved(player: Player, tracker: RegionTracker) {}

    /** Whether [tracker] is still one of the instances [tick] draws for [player]. */
    protected fun isShown(player: Player, tracker: RegionTracker): Boolean =
        shown[player.uniqueId]?.contains(tracker) == true

    final override fun tick() {
        val carried = region.resolveDefinition()?.isCarried == true
        for (player in players) {
            if (editRegistry.isSuppressed(player.uniqueId, entryId, region)) {
                shown.remove(player.uniqueId)
                onDisplayPlayerRemoved(player)
                continue
            }
            val trackers = trackersOf(player, carried)
            val current = trackers.toSet()
            val previous = shown.put(player.uniqueId, current).orEmpty()
            for (gone in previous - current) onInstanceRemoved(player, gone)
            for (tracker in trackers) {
                // A placement that stops resolving takes the region away, so what was drawn for it
                // has to go too. It is drawn again once the placement resolves.
                val transform = tracker.lastTransform ?: run {
                    onInstanceRemoved(player, tracker)
                    continue
                }
                // Every artifact these displays send carries raw coordinates and no world, so a
                // viewer in another world would be shown the boundary at the same coordinates
                // where they stand. Their artifacts are cleaned up rather than left behind,
                // because the restore paths refuse to touch a player who is elsewhere.
                if (transform.world.identifier != player.world.uid.toString()) {
                    onInstanceRemoved(player, tracker)
                    continue
                }
                renderForPlayer(player, tracker, transform)
            }
        }
    }

    private fun trackersOf(player: Player, carried: Boolean): List<RegionTracker> {
        if (carried) return instancesInSight(player)
        return listOfNotNull(subscriptions[player.uniqueId]?.tracker)
    }

    /**
     * The instances of a carried region [player] can be shown. With a bounded render area an
     * instance whose bounding box the window does not reach has no sample to draw, so it is left
     * out before anything is sampled.
     */
    private fun instancesInSight(player: Player): List<RegionTracker> {
        val instances = engine.allInstances(region, player)
        val window = area.window(player) ?: return instances
        return instances.filter { instance -> instance.cachedAabb?.let(window::reaches) != false }
    }

    /**
     * The window to filter samples with, or `null` when the display renders the full
     * boundary.
     */
    protected fun nearWindow(player: Player): NearWindow? = area.window(player)

    override fun dispose() {
        subscriptions.values.forEach(RegionEngine.Subscription::cancel)
        subscriptions.clear()
        shown.clear()
        super.dispose()
    }

    /**
     * Render the boundary for [player]. Implementations may call
     * `tracker.shape.sampleBoundary(density)` to obtain local frame samples and map them
     * through [transform] to world space, or sample the world directly like the ground
     * outline displays.
     */
    protected abstract fun renderForPlayer(player: Player, tracker: RegionTracker, transform: ResolvedTransform)
}
