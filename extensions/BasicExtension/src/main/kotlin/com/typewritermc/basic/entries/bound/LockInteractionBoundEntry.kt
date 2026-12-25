package com.typewritermc.basic.entries.bound

import com.github.retrooper.packetevents.protocol.entity.type.EntityTypes
import com.github.retrooper.packetevents.protocol.packettype.PacketType.Play
import com.github.retrooper.packetevents.wrapper.play.client.WrapperPlayClientInteractEntity
import com.github.retrooper.packetevents.wrapper.play.client.WrapperPlayClientPlayerInput
import com.github.retrooper.packetevents.wrapper.play.client.WrapperPlayClientPlayerPosition
import com.github.retrooper.packetevents.wrapper.play.client.WrapperPlayClientPlayerPositionAndRotation
import com.github.retrooper.packetevents.wrapper.play.client.WrapperPlayClientTeleportConfirm
import com.github.retrooper.packetevents.wrapper.play.server.WrapperPlayServerPlayerPositionAndLook
import com.typewritermc.core.books.pages.Colors
import com.typewritermc.core.entries.Ref
import com.typewritermc.core.entries.priority
import com.typewritermc.core.extension.annotations.Entry
import com.typewritermc.core.extension.annotations.WithRotation
import com.typewritermc.core.interaction.InteractionBound
import com.typewritermc.core.interaction.InteractionBoundState
import com.typewritermc.core.interaction.context
import com.typewritermc.core.utils.point.Position
import com.typewritermc.core.utils.point.distanceSquared
import com.typewritermc.core.utils.switchContext
import com.typewritermc.engine.paper.entry.*
import com.typewritermc.engine.paper.entry.dialogue.DialogueTrigger
import com.typewritermc.engine.paper.entry.entries.ConstVar
import com.typewritermc.engine.paper.entry.entries.EventTrigger
import com.typewritermc.engine.paper.entry.entries.Var
import com.typewritermc.engine.paper.extensions.packetevents.meta
import com.typewritermc.engine.paper.extensions.packetevents.spectateEntity
import com.typewritermc.engine.paper.extensions.packetevents.stopSpectatingEntity
import com.typewritermc.engine.paper.interaction.*
import com.typewritermc.engine.paper.utils.*
import com.typewritermc.engine.paper.utils.GenericPlayerStateProvider.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.future.await
import me.tofaa.entitylib.meta.display.TextDisplayMeta
import me.tofaa.entitylib.meta.mobs.villager.VillagerMeta
import me.tofaa.entitylib.wrapper.WrapperEntity
import org.bukkit.entity.Player
import org.bukkit.event.EventHandler
import org.bukkit.event.EventPriority
import org.bukkit.event.entity.EntityDamageByBlockEvent
import org.bukkit.event.entity.EntityDamageByEntityEvent
import org.bukkit.event.entity.EntityDamageEvent
import org.bukkit.event.entity.PlayerDeathEvent
import org.geysermc.geyser.api.connection.GeyserConnection
import java.util.*

// The max distance the entity can be from the player before it gets teleported.
private const val MAX_PLAYER_DISTANCE_SQUARED = 4 * 4

// The max distance between from and to before we cut
private const val MAX_CUT_DISTANCE_SQUARED = 25 * 25

@Entry(
    "lock_interaction_bound",
    "An interaction bound that locks the camera for the player",
    Colors.MEDIUM_PURPLE,
    "ic:round-video-camera-front"
)
/**
 * The `Lock Interaction Bound` entry is an interaction bound that locks the camera for the player.
 * Sometimes you want the camera to be at a fixed location but don't want to use a Temporal Sequence.
 *
 * If the state is `INTERRUPTING`, the player will be able to leave the interaction by pressing shift.
 * If the state is `BLOCKING`, the player won't be able to leave the interaction.
 *
 * ## How could this be used?
 * This could be used for a setup screen where the player's camera is locked to a specific location.
 */
class LockInteractionBoundEntry(
    override val id: String = "",
    override val name: String = "",
    override val criteria: List<Criteria> = emptyList(),
    override val modifiers: List<Modifier> = emptyList(),
    override val triggers: List<Ref<TriggerableEntry>> = emptyList(),
    override val interruptTriggers: List<Ref<TriggerableEntry>> = emptyList(),
    @WithRotation
    val targetPosition: Optional<Var<Position>> = Optional.empty(),
) : InteractionBoundEntry {
    override fun build(player: Player): InteractionBound {
        return LockInteractionBound(
            player,
            targetPosition.orElseGet { ConstVar(player.position) },
            priority,
            interruptTriggers.eventTriggers,
        )
    }
}

class LockInteractionBound(
    private val player: Player,
    private var targetPosition: Var<Position>,
    override var priority: Int,
    override var interruptionTriggers: List<EventTrigger>,
) : ListenerInteractionBound {
    private var handler: LockInteractionBoundHandler? = null
    private var playerState: PlayerState? = null
    private var previousPosition: Position = Position.ORIGIN
    private var interceptor: InterceptionBundle? = null
    private var confirmationInput: ConfirmationRegistration? = null
    private var floatingKickHold: FloatingKickHold? = null

    override suspend fun initialize() {
        super.initialize()
        if (player.boundState == InteractionBoundState.IGNORING) {
            return
        }
        setup()
    }

    private suspend fun setup() {
        require(playerState == null)
        // Flight is not captured. The bound only tells the client it can fly, so there is none to put back.
        playerState = player.state(LOCATION)
        floatingKickHold = player.holdFloatingKick()
        player.sendFakeFlight()
        // For bedrock players we don't need to fake the inventory as we already hide the hotbar and item.
        if (!player.isFloodgate) {
            player.fakeClearInventory()
        }

        Dispatchers.Sync.switchContext {
            // TODO: Remove this and the release in teardown once the visibility extension is
            // released. Hiding the other players becomes opt in through a visibility rule, because
            // opting out of it here is not possible.
            server.onlinePlayers.forEach {
                playerHides.hide(this@LockInteractionBound, it, player)
                playerHides.hide(this@LockInteractionBound, player, it)
            }
        }

        interceptor = player.interceptPackets {
            keepFakeFlight()
            Play.Client.PLAYER_INPUT { event ->
                val packet = WrapperPlayClientPlayerInput(event)
                if (packet.isForward || packet.isBackward || packet.isLeft || packet.isRight) {
                    when (player.boundState) {
                        InteractionBoundState.BLOCKING -> event.isCancelled = true
                        InteractionBoundState.INTERRUPTING -> player.interruptInteraction()
                        InteractionBoundState.IGNORING -> {}
                    }
                    return@PLAYER_INPUT
                }

                if (!packet.isJump && !packet.isShift) return@PLAYER_INPUT
                // A player with a confirmation open has that press picked up by the registered input.
                if (player.keyOffered != null) return@PLAYER_INPUT
                DialogueTrigger.NEXT_OR_SKIP_ANIMATION.triggerFor(player, player.interactionContext ?: context())
            }
            // We want to fake the player's location on the client because otherwise they will interact with
            // themselves crash kicking themselves off the server.
            Play.Client.INTERACT_ENTITY { event ->
                val packet = WrapperPlayClientInteractEntity(event)
                // Don't allow the player to interact with themselves.
                if (player.entityId != packet.entityId) return@INTERACT_ENTITY
                event.isCancelled = true
            }

            // We want to fake the position on the client otherwise we might see the player itself.
            Play.Server.PLAYER_POSITION_AND_LOOK { event ->
                val packet = WrapperPlayServerPlayerPositionAndLook(event)
                packet.y += 500
            }
            // Since 26.3 the client answers a teleport with its position, which has the fake height in it.
            Play.Client.TELEPORT_CONFIRM { event ->
                val packet = WrapperPlayClientTeleportConfirm(event)
                packet.y -= 500
            }
            Play.Client.PLAYER_POSITION { event ->
                val packet = WrapperPlayClientPlayerPosition(event)
                packet.position = packet.position.withY(packet.position.y - 500)
            }
            Play.Client.PLAYER_POSITION_AND_ROTATION { event ->
                val packet = WrapperPlayClientPlayerPositionAndRotation(event)
                packet.position = packet.position.withY(packet.position.y - 500)
            }

            // If the player is a bedrock player, we don't need to fake the inventory, as we can just hide it.
            if (player.isFloodgate) return@interceptPackets
            keepFakeInventory()
        }

        val startPosition = targetPosition.get(player)
        previousPosition = startPosition
        handler =
            player.geyserConnection?.let {
                BedrockLockInteractionBoundHandler(player, it, startPosition)
            } ?: JavaLockInteractionBoundHandler(player, targetPosition !is ConstVar<*>, startPosition)
        handler?.initialize()

        confirmationInput = player.takeOverConfirmationInput(PlayerInputConfirmationInput(player))
    }

    private suspend fun dispose() {
        confirmationInput?.dispose()
        confirmationInput = null
        interceptor?.cancel()
        interceptor = null
        handler?.dispose()
        handler = null
        if (!player.isFloodgate) {
            player.restoreInventory()
        }
        Dispatchers.Sync.switchContext {
            // Revealed only after the player is restored, so nobody sees them reappear at the
            // position the bound moved them to.
            player.restore(playerState)
            player.sendRealAbilities()
            floatingKickHold?.release()
            floatingKickHold = null
            playerHides.release(this@LockInteractionBound)
            playerState = null
        }
    }


    @EventHandler(priority = EventPriority.HIGHEST)
    fun onPlayerDamaged(event: EntityDamageEvent) {
        if (event.entity.uniqueId != player.uniqueId) return
        val player = event.entity as? Player ?: return
        if (player.boundState == InteractionBoundState.IGNORING) return
        event.isCancelled = true
    }

    @EventHandler(priority = EventPriority.HIGHEST)
    fun onPlayerDamaged(event: EntityDamageByEntityEvent) = onPlayerDamaged(event as EntityDamageEvent)

    @EventHandler(priority = EventPriority.HIGHEST)
    fun onPlayerDamaged(event: EntityDamageByBlockEvent) = onPlayerDamaged(event as EntityDamageEvent)

    @EventHandler(priority = EventPriority.HIGHEST)
    fun onPlayerDeath(event: PlayerDeathEvent) {
        if (event.entity.uniqueId != player.uniqueId) return
        val player = event.player
        if (player.boundState == InteractionBoundState.IGNORING) return
        event.isCancelled = true
    }


    override suspend fun tick() {
        super.tick()
        if (player.boundState == InteractionBoundState.IGNORING) {
            return
        }

        if (targetPosition is ConstVar<*> || handler == null) return
        val newPosition = targetPosition.get(player)
        handler?.move(previousPosition, newPosition, true)
        previousPosition = newPosition
    }

    override suspend fun boundStateChange(
        previousBoundState: InteractionBoundState,
        newBoundState: InteractionBoundState
    ) {
        if (newBoundState == InteractionBoundState.IGNORING) {
            dispose()
            return
        }
        if (previousBoundState == InteractionBoundState.IGNORING) {
            setup()
            return
        }
    }

    override suspend fun transitionTo(bound: InteractionBound): Boolean {
        if (bound !is LockInteractionBound) return true
        if (handler == null || interceptor == null || playerState == null) return true
        targetPosition = bound.targetPosition
        priority = bound.priority
        interruptionTriggers = bound.interruptionTriggers
        handler?.move(previousPosition, targetPosition.get(player), targetPosition !is ConstVar<*>)
        previousPosition = targetPosition.get(player)
        return false
    }

    override suspend fun teardown() {
        dispose()
    }
}

private sealed interface LockInteractionBoundHandler {
    suspend fun initialize()
    suspend fun move(from: Position, to: Position, canMove: Boolean)
    suspend fun dispose()
}

private class JavaLockInteractionBoundHandler(
    private val player: Player,
    private var canMove: Boolean,
    private val startPosition: Position,
) : LockInteractionBoundHandler {
    private var entity: WrapperEntity = createEntity()
    private var lastPosition: Position = startPosition

    private val positionYCorrection: Double by lazy {
        if (!canMove) return@lazy 0.0
        player.eyeHeight
    }

    override suspend fun initialize() {
        setupEntity(startPosition)
    }

    override suspend fun move(from: Position, to: Position, canMove: Boolean) {
        lastPosition = to
        if (from.world != to.world) {
            teardownEntity()
            setupEntity(to)
            return
        }

        if (this.canMove != canMove) {
            this.canMove = canMove
            val target = to.withY { it + positionYCorrection }
            moveToNewEntity(target)
            return
        }

        val target = to.withY { it + positionYCorrection }
        /// If the distance is too big, we make a jump.
        if ((from.distanceSquared(target) ?: Double.NEGATIVE_INFINITY) > MAX_CUT_DISTANCE_SQUARED) {
            moveToNewEntity(target)
            return
        }

        entity.rotateHead(target.yaw, target.pitch)
        entity.teleport(target.toPacketLocation())

        if ((player.position.distanceSquared(to) ?: Double.NEGATIVE_INFINITY) > MAX_PLAYER_DISTANCE_SQUARED) {
            player.teleportAsync(to.toBukkitLocation()).await()
        }
    }

    private suspend fun moveToNewEntity(to: Position) {
        val newEntity = createEntity()
        newEntity.spawn(to.toPacketLocation())
        newEntity.addViewer(player.uniqueId)

        player.teleportAsync(to.toBukkitLocation()).await()
        player.spectateEntity(newEntity)

        entity.despawn()
        entity.remove()
        entity = newEntity
    }

    override suspend fun dispose() {
        teardownEntity()
    }


    private fun createEntity(): WrapperEntity {
        // If the position cannot change, we want to use a village instead of a text display.
        // Because it means that the players bounding box will not change, resulting in a better experience.
        if (!canMove) {
            return WrapperEntity(EntityTypes.VILLAGER).meta<VillagerMeta> {
                this.isInvisible = true
            }
        }
        return WrapperEntity(EntityTypes.TEXT_DISPLAY)
            .meta<TextDisplayMeta> {
                positionRotationInterpolationDuration = BASE_INTERPOLATION
            }
    }

    private suspend fun setupEntity(position: Position) {
        player.teleportAsync(position.toBukkitLocation()).await()
        entity.spawn(position.withY { it + positionYCorrection }.toPacketLocation())
        entity.addViewer(player.uniqueId)
        player.spectateEntity(entity)
    }


    private fun teardownEntity() {
        player.stopSpectatingEntity()
        entity.removeViewer(player.uniqueId)
        entity.remove()
    }

    companion object {
        // The default interpolation duration in frames.
        const val BASE_INTERPOLATION = 7
    }
}

private class BedrockLockInteractionBoundHandler(
    private val player: Player,
    private val geyserConnection: GeyserConnection,
    private val startPosition: Position,
) : LockInteractionBoundHandler {
    private val cameraLockId = UUID.randomUUID()


    private val positionYCorrection: Double by lazy {
        player.eyeHeight
    }

    override suspend fun initialize() {
        val position = startPosition.withY { it + positionYCorrection }
        player.teleportAsync(position.toBukkitLocation()).await()
        geyserConnection.setupCamera(cameraLockId)
        geyserConnection.forceCameraPosition(position)
    }

    override suspend fun move(from: Position, to: Position, canMove: Boolean) {
        val position = to.withY { it + positionYCorrection }
        if (from.world != to.world) {
            player.teleportAsync(to.toBukkitLocation()).await()
            geyserConnection.forceCameraPosition(position)
            return
        }
        geyserConnection.interpolateCameraPosition(position)
        if ((player.position.distanceSquared(to) ?: Double.NEGATIVE_INFINITY) > MAX_PLAYER_DISTANCE_SQUARED) {
            player.teleportAsync(to.toBukkitLocation()).await()
        }
    }

    override suspend fun dispose() {
        geyserConnection.resetCamera(cameraLockId)
    }
}