package com.typewritermc.engine.paper

import com.destroystokyo.paper.event.server.ServerTickEndEvent
import com.typewritermc.engine.events.TickEnds
import com.typewritermc.engine.minecraft.item.Hands
import com.typewritermc.engine.minecraft.item.Inventory
import com.typewritermc.engine.minecraft.player.CanBeLocked
import com.typewritermc.engine.minecraft.player.CanBurn
import com.typewritermc.engine.minecraft.player.CanMove
import com.typewritermc.engine.minecraft.player.CanSwitchServer
import com.typewritermc.engine.minecraft.player.GameMode
import com.typewritermc.engine.minecraft.player.HasGameMode
import com.typewritermc.engine.minecraft.player.HasHotbar
import com.typewritermc.engine.minecraft.player.HasInventory
import com.typewritermc.engine.minecraft.player.HasOwnWorld
import com.typewritermc.engine.minecraft.player.HasPotionEffects
import com.typewritermc.engine.minecraft.player.HasRichChat
import com.typewritermc.engine.minecraft.player.HasTabList
import com.typewritermc.engine.minecraft.player.Hotbar
import com.typewritermc.engine.minecraft.player.TargetBlock
import com.typewritermc.engine.minecraft.space.Location
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.engine.minecraft.space.Rotation
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.engine.paper.item.PaperStacks
import com.typewritermc.engine.paper.text.toComponent
import com.typewritermc.events.EventKey
import com.typewritermc.events.Outcome
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.Serving
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.events.ruleState
import com.typewritermc.identity.Identity
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.minecraftSession
import net.kyori.adventure.text.Component
import org.bukkit.Bukkit
import org.bukkit.FluidCollisionMode
import org.bukkit.attribute.Attribute
import org.bukkit.entity.Player
import org.bukkit.event.Cancellable
import org.bukkit.event.EventPriority
import org.bukkit.event.HandlerList
import org.bukkit.event.Listener
import org.bukkit.event.player.PlayerEvent
import org.bukkit.plugin.Plugin
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import java.util.logging.Logger
import kotlin.reflect.KClass
import kotlin.reflect.typeOf
import com.typewritermc.events.Event as TypewriterEvent
import org.bukkit.event.Event as BukkitEvent

/**
 * Turns Bukkit events into Typewriter events. [listen] registers one handler for one Bukkit event class and returns the
 * handle that unregisters it; [source] makes a whole [Source] of a Paper event, so an extension writes only the
 * conversion:
 *
 * ```kotlin
 * class BlockBreakSource(paper: PaperEvents, stacks: PaperStacks) : Source<BlockBreak, Unit> by
 *     paper.source(BlockBreakEvent::class, BlockBreak::class, { player }, causedBy = { player }) {
 *         BlockBreak(player.protagonist, block.blockData.typed, block.place, stacks.heldBy(player))
 *     }
 * ```
 *
 * Registration happens before [listen] returns, on the calling thread: Bukkit's handler lists are synchronized, so
 * registering from any thread orders before any later Paper event. Closing unregisters every listener this made that is
 * still registered.
 */
class PaperEvents(
    private val plugin: Plugin,
) : AutoCloseable {
    private val listeners = ConcurrentHashMap.newKeySet<Listener>()

    /**
     * Calls [handle] for every [type] event Paper raises at [priority], skipping one already cancelled when
     * [ignoreCancelled], until the returned handle closes.
     */
    fun <B : BukkitEvent> listen(
        type: KClass<B>,
        priority: EventPriority = EventPriority.NORMAL,
        ignoreCancelled: Boolean = true,
        handle: (B) -> Unit,
    ): AutoCloseable {
        val listener = object : Listener {}
        listeners += listener
        // Never deferred to Bukkit's scheduler: it runs a task only inside the next tick, after that tick's start.
        plugin.server.pluginManager.registerEvent(
            type.java,
            listener,
            priority,
            { _, event -> if (type.isInstance(event)) handle(type.java.cast(event)) },
            plugin,
            ignoreCancelled,
        )
        return AutoCloseable {
            listeners -= listener
            HandlerList.unregisterAll(listener)
        }
    }

    override fun close() {
        val registered = listeners.toList()
        listeners.clear()
        // HandlerList synchronizes removal too. Paper rejects scheduled tasks during plugin shutdown.
        registered.forEach(HandlerList::unregisterAll)
    }

    /**
     * The source of [event] from Paper's [type]: each [type] event of a [player] whose protagonist the source serves is
     * converted by [convert], which returns null when it does not apply, and decided. [causedBy] names the player whose own
     * doing this one is, who becomes its [origin][com.typewritermc.events.Origin]. Leave it out for what only happens to a
     * player, such as a respawn: several equal ones in one tick then each start their links, while an autoclick starts them
     * once.
     *
     * A deny cancels a cancellable Paper event, or does [PaperEventPolicy.deny] for an event that is refused another way;
     * [apply] applies anything else of the outcome, such as a change. A Paper event already cancelled before Typewriter's
     * listener is skipped, unless [PaperEventPolicy.ignoreCancelled] leaves that to [convert]. The listener registers when the
     * source is made and lives until [close], because Paper fixes the listeners of an event when it raises it: a source the
     * engine opens while Paper raises a join, for the session that join claimed, still converts that join. While the
     * source is closed or serves no protagonist it converts nothing.
     */
    @Suppress("LongParameterList") // Each is one independent fact about the event, and most sources leave out half.
    fun <B : BukkitEvent, E : TypewriterEvent> source(
        type: KClass<B>,
        event: KClass<E>,
        player: B.() -> Player?,
        causedBy: B.() -> Player? = { null },
        policy: PaperEventPolicy<B> = PaperEventPolicy(),
        apply: B.(Outcome<E>) -> Unit = {},
        convert: B.() -> E?,
    ): Source<E, Unit> {
        val paper = PaperSource(type, event, player, causedBy, policy, apply, convert)
        // An object rather than a class of its own: the engine finds its parts by class, and builds this one through
        // the extension's source that delegates to it.
        return object : Source<E, Unit> {
            override val event: KClass<E> = event
            override val subscription: KClass<Unit> = Unit::class

            override fun open(sink: Sink<E>): Serving<Unit> = paper.open(sink)
        }
    }

    /** [source] for a Paper player event, whose player is its subject. */
    fun <B : PlayerEvent, E : TypewriterEvent> playerSource(
        type: KClass<B>,
        event: KClass<E>,
        causedBy: B.() -> Player? = { null },
        policy: PaperEventPolicy<B> = PaperEventPolicy(),
        apply: B.(Outcome<E>) -> Unit = {},
        convert: B.() -> E?,
    ): Source<E, Unit> = source(type, event, { player }, causedBy, policy, apply, convert)

    /** The listening of a Paper event source, which [PaperEvents.source] serves as a [Source]. */
    @Suppress("LongParameterList") // As [source].
    private inner class PaperSource<B : BukkitEvent, E : TypewriterEvent>(
        private val type: KClass<B>,
        private val event: KClass<E>,
        private val player: B.() -> Player?,
        private val causedBy: B.() -> Player?,
        policy: PaperEventPolicy<B>,
        private val apply: B.(Outcome<E>) -> Unit,
        private val convert: B.() -> E?,
    ) {
        private val warnedUncancellable = AtomicBoolean()

        /** The sink of the open source and the protagonists it serves; changed by the engine, read on Paper's threads. */
        private val serving = AtomicReference<OpenSource<E>?>(null)

        init {
            listen(type, policy.priority, policy.ignoreCancelled) { raised ->
                val open = serving.get() ?: return@listen
                val subject = raised.player() ?: return@listen
                if (subject.protagonist !in open.served) return@listen
                val occurrence = raised.convert() ?: return@listen
                open.sink.decide(occurrence, raised.causedBy()?.eventOrigin) { outcome ->
                    if (outcome is Outcome.Denied) {
                        policy.deny?.invoke(raised) ?: raised.cancel()
                    }
                    raised.apply(outcome)
                }
            }
        }

        fun open(sink: Sink<E>): Serving<Unit> {
            serving.set(OpenSource(sink, emptySet()))
            return object : Serving<Unit> {
                override fun changed(
                    opened: Set<EventKey<Unit>>,
                    closed: Set<EventKey<Unit>>,
                ) {
                    val removed = closed.mapTo(hashSetOf<Identity?>(), EventKey<Unit>::subject)
                    serving.updateAndGet { it?.copy(served = it.served - removed + opened.map(EventKey<Unit>::subject)) }
                }

                override fun close() = serving.set(null)
            }
        }

        private fun B.cancel() {
            if (this is Cancellable) {
                isCancelled = true
            } else if (warnedUncancellable.compareAndSet(false, true)) {
                logger.warning("A handler denied ${event.simpleName}, whose Paper event ${type.simpleName} cannot be cancelled.")
            }
        }
    }

    private companion object {
        val logger: Logger = Logger.getLogger(PaperEvents::class.java.name)
    }
}

/** When to listen for a Paper event and how to deny it when ordinary cancellation does not apply. */
class PaperEventPolicy<B : BukkitEvent>(
    val priority: EventPriority = EventPriority.NORMAL,
    val ignoreCancelled: Boolean = true,
    val deny: (B.() -> Unit)? = null,
)

/** The sink of an open Paper event source with the protagonists it serves; each change replaces it whole. */
private data class OpenSource<E : TypewriterEvent>(
    val sink: Sink<E>,
    val served: Set<Identity?>,
)

/** What overrides can make another one for a player. */
internal class PaperShown(
    world: PaperOwnWorld,
    body: PaperOwnBody,
    hotbar: PaperOwnHotbar,
) : HasOwnWorld by world,
    HasTabList by world,
    HasGameMode by body,
    CanBeLocked by body,
    HasHotbar by hotbar

/** The live object of an online protagonist on this Paper: a player that can be messaged, moved and changed. */
class PaperProtagonist private constructor(
    val player: Player,
    body: PaperBody,
    inventory: PaperInventory,
    effects: PaperPotionEffects,
    servers: PaperServerSwitch,
    shown: PaperShown,
) : HasRichChat,
    CanMove by body,
    CanBurn by body,
    HasInventory by inventory,
    HasPotionEffects by effects,
    CanSwitchServer by servers,
    HasOwnWorld by shown,
    HasTabList by shown,
    HasGameMode by shown,
    CanBeLocked by shown,
    HasHotbar by shown {
    internal constructor(
        player: Player,
        plugin: Plugin,
        items: PaperItems,
        stacks: PaperStacks,
    ) : this(
        player,
        PaperBody(player, plugin),
        PaperInventory(player, plugin, items, stacks),
        PaperPotionEffects(player, plugin),
        PaperServerSwitch(player, plugin),
        PaperShown(PaperOwnWorld(player, plugin), PaperOwnBody(player, plugin), PaperOwnHotbar(player, plugin, items)),
    )

    override fun send(message: String) = player.sendMessage(Component.text(message))

    override fun send(message: RichText) = player.sendMessage(message.toComponent())
}

/** Finds the online player of a Minecraft protagonist; any other protagonist has no live object here. */
class PaperProtagonists(
    private val plugin: Plugin,
    private val online: SessionListener,
    private val items: PaperItems,
    private val stacks: PaperStacks,
) : RuleProvider {
    override val id = "typewriter.paper.protagonist"
    override val inputs = listOf(RuleInput("protagonist", typeOf<Protagonist>()))
    override val result = typeOf<PaperProtagonist>()
    override val effectful = true

    override val state = online.snapshots.ruleState { RuleAnswer.Ready(it.token) }

    override fun peek(values: List<Any?>) = RuleAnswer.Ready(find(values.single() as Protagonist))

    override suspend fun resolve(values: List<Any?>): PaperProtagonist? = find(values.single() as Protagonist)

    private fun find(identity: Protagonist): PaperProtagonist? =
        online.player(plugin, identity)?.let { PaperProtagonist(it, plugin, items, stacks) }
}

/**
 * What an online protagonist's player is like now. It only reads, so a live writer can take it where it could not take a
 * [PaperProtagonist]. Each property asks Paper when it is read, so read it on the thread that owns the player and keep
 * the value, not this.
 */
class PaperPlayerState internal constructor(
    private val player: Player,
    private val stacks: PaperStacks,
) {
    val protagonist: Protagonist get() = player.protagonist
    val session: Session get() = player.session
    val name: String get() = player.name
    val health: Double get() = player.health

    /** The game mode the player gets back when no override gives them another. */
    val ownGameMode: GameMode get() = player.ownGameMode.typed

    /** Whether it rains in the player's world, whatever they are shown. */
    val raining: Boolean get() = player.world.hasStorm()

    /** The time of day in the player's world in ticks, whatever they are shown. */
    val worldTime: Int get() = player.world.time.toInt()

    /** How fast the player walks before anything changes it, whatever Typewriter makes of it. */
    val walkSpeed: Double get() = player.getAttribute(Attribute.MOVEMENT_SPEED)?.baseValue ?: 0.0

    val position: Position get() = player.location.position
    val rotation: Rotation get() = position.let { Rotation(it.yaw, it.pitch) }
    val inventory: Inventory get() = stacks.inventory(player)

    /** The items the player has in their hotbar once nothing was lent to them. One that cannot be fully read is left out. */
    val ownHotbar: Hotbar get() = stacks.ownHotbar(player)

    /** What the player holds in both hands, or null when an item there cannot be fully read. */
    val hands: Hands? get() = stacks.hands(player)

    /** The block the player looks at, through fluids, as far away as the game's own debug screen names one. */
    val targetBlock: TargetBlock?
        get() {
            val hit = player.rayTraceBlocks(TARGET_RANGE, FluidCollisionMode.NEVER) ?: return null
            val block = hit.hitBlock?.place ?: return null
            val side = hit.hitBlockFace?.side ?: return null
            val point = hit.hitPosition
            return TargetBlock(block, side, Location(block.world, point.x, point.y, point.z))
        }

    private companion object {
        const val TARGET_RANGE = 20.0
    }
}

/** Finds what the online player of a Minecraft protagonist is like now, for live writers. */
class PaperPlayerStates(
    private val plugin: Plugin,
    private val online: SessionListener,
    private val stacks: PaperStacks,
) : RuleProvider {
    override val id = "typewriter.paper.player_state"
    override val inputs = listOf(RuleInput("protagonist", typeOf<Protagonist>()))
    override val result = typeOf<PaperPlayerState>()
    override val sampled = true

    override val state = online.snapshots.ruleState { RuleAnswer.Ready(it.token) }

    override fun peek(values: List<Any?>) = RuleAnswer.Ready(find(values.single() as Protagonist))

    override suspend fun resolve(values: List<Any?>): PaperPlayerState? = find(values.single() as Protagonist)

    private fun find(identity: Protagonist): PaperPlayerState? = online.player(plugin, identity)?.let { PaperPlayerState(it, stacks) }
}

/** The online player of [identity], or null for one that is no Minecraft player here. */
internal fun SessionListener.player(
    plugin: Plugin,
    identity: Protagonist,
): Player? {
    if (identity.principal.kind != PrincipalId.MINECRAFT) return null
    val uuid = runCatching { UUID.fromString(identity.principal.id) }.getOrNull() ?: return null
    return if (minecraftSession(uuid) in sessions) plugin.server.getPlayer(uuid) else null
}

/** Paper's server tick end, where the engine's parked chains start: a chain a tick parked starts right after it. */
class PaperTickEnds(
    private val events: PaperEvents,
) : TickEnds {
    override val owned: Boolean get() = Bukkit.isPrimaryThread()

    override fun each(ended: () -> Unit): AutoCloseable = events.listen(ServerTickEndEvent::class, EventPriority.MONITOR) { ended() }
}
