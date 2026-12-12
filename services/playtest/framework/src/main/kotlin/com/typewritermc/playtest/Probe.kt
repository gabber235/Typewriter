package com.typewritermc.playtest

import skirout.harness.v1.wire.GameMode
import skirout.harness.v1.wire.PlayerAction
import skirout.harness.v1.wire.ProbeAction
import skirout.harness.v1.wire.WorldAction
import java.util.UUID

/**
 * The framework's Paper probe: arrangements and stimuli that run inside Paper on its main thread. Each
 * call returns once Paper sent the clients of the players it concerns all it caused, and is the latest
 * stimulus: the windows after it count only what the players perceive from then on. Positions count from
 * the middle of the attempt's region. Every attempt finds its players wiped, as players who never
 * played, so a requirement arranges only what it needs beyond that.
 */
class Probe internal constructor(
    private val attempt: Attempt,
) {
    /** Paper sends [text] to [to] as a chat line. */
    suspend fun chat(
        to: GamePlayer,
        text: String,
    ): Unit = chat(listOf(to), text)

    /** Paper sends [text] to each of [to] as a chat line, all between the same two ticks. */
    suspend fun chat(
        to: List<GamePlayer>,
        text: String,
    ): Unit = run(to, PlayerAction.createChat(text = text))

    /** [player] plays in [mode] from now on. */
    suspend fun gameMode(
        player: GamePlayer,
        mode: GameMode,
    ): Unit = run(listOf(player), PlayerAction.GameModeWrapper(mode))

    /** [player] sees the time of day stand still at [time] ticks: 0 is sunrise, 6000 noon, 18000 midnight. */
    suspend fun time(
        player: GamePlayer,
        time: Long,
    ): Unit = run(listOf(player), PlayerAction.createTime(time = time))

    /** [player] stands at [at], looking as it faces. */
    suspend fun teleport(
        player: GamePlayer,
        at: Position,
    ): Unit =
        run(
            listOf(player),
            PlayerAction.createTeleport(
                x = attempt.region.worldX(at.x),
                y = at.y,
                z = attempt.region.worldZ(at.z),
                yaw = at.yaw,
                pitch = at.pitch,
            ),
        )

    /** [player]'s inventory [slot] holds [count] of [item]: 0 to 8 is the hotbar, 9 to 35 the rest, 40 the off hand. */
    suspend fun give(
        player: GamePlayer,
        slot: Int,
        item: String,
        count: Int = 1,
    ): Unit = run(listOf(player), PlayerAction.createGive(slot = slot, item = item.id(), count = count))

    /** Paper writes [player]'s data to disk now, as it does when the player quits or the world saves. */
    suspend fun save(player: GamePlayer): Unit = run(listOf(player), PlayerAction.SAVE)

    /** [player] holds hotbar [slot], 0 to 8. */
    suspend fun selectSlot(
        player: GamePlayer,
        slot: Int,
    ): Unit = run(listOf(player), PlayerAction.createSelectSlot(slot = slot))

    /** Every block from [from] to [to], both included, becomes [block], a block state such as `stone`. */
    suspend fun fill(
        from: BlockPos,
        to: BlockPos,
        block: String,
    ): Unit =
        run(attempt.players, WorldAction.createFill(from = attempt.region.world(from), to = attempt.region.world(to), block = block.id()))

    /**
     * The block at [at] becomes [block], a block state such as `oak_leaves[persistent=true]`, and every
     * player of the attempt watches it, so `block(ref)` facts can judge it.
     */
    suspend fun block(
        at: BlockPos,
        block: String,
    ): BlockRef {
        run(attempt.players, WorldAction.createBlock(at = attempt.region.world(at), block = block.id()))
        return BlockRef(at, block.id())
    }

    /**
     * An entity of [type] stands still at [at] facing its yaw, [invisible] as the invisibility effect makes
     * it, and every player of the attempt watches it. When a player hits it, its name tag shows [onHit];
     * when a player uses it, [onClick].
     */
    suspend fun spawn(
        type: String,
        at: Position,
        invisible: Boolean = false,
        onHit: String? = null,
        onClick: String? = null,
    ): EntityRef = spawn(attempt.players, type, at, packetOnly = false, invisible, NameTags(onHit, onClick))

    /**
     * An entity of [type] that only [player]'s client knows, as Paper never holds it, standing still at
     * [at] facing its yaw. It reacts like [spawn]'s entity: its name tag shows [onHit] or [onClick].
     */
    suspend fun packetEntity(
        player: GamePlayer,
        type: String,
        at: Position,
        onHit: String? = null,
        onClick: String? = null,
    ): EntityRef = spawn(listOf(player), type, at, packetOnly = true, invisible = false, NameTags(onHit, onClick))

    /** Paper cancels every break of [block], as a protection plugin would. */
    suspend fun cancelBreaking(block: BlockRef): Unit =
        run(attempt.players, WorldAction.createCancelBreaking(at = attempt.region.world(block.at)))

    /**
     * The command `/name` exists for every player of the attempt and nobody else: its argument suggests
     * each of [suggests] that starts with what is typed, and running it answers with a chat line of
     * [answer], a space and the arguments.
     */
    suspend fun command(
        name: String,
        suggests: List<String>,
        answer: String,
    ): Unit = run(attempt.players, PlayerAction.createCommand(name = name, suggestions = suggests, answer = answer))

    /** What an entity's name tag shows when a player hits it, [onHit], and when a player uses it, [onClick]. */
    private class NameTags(
        val onHit: String?,
        val onClick: String?,
    )

    /**
     * A new entity of [type] at [at] for [players], which watch it: one Paper holds, or with [packetOnly] one
     * only their clients know.
     */
    private suspend fun spawn(
        players: List<GamePlayer>,
        type: String,
        at: Position,
        packetOnly: Boolean,
        invisible: Boolean,
        nameTags: NameTags,
    ): EntityRef {
        val entity = EntityRef(UUID.randomUUID(), type.id())
        val (worldX, worldZ) = attempt.region.worldX(at.x) to attempt.region.worldZ(at.z)
        val (y, yaw) = at.y to at.yaw
        val (onHit, onClick) = nameTags.onHit to nameTags.onClick
        val uuid = entity.uuid.toString()
        if (packetOnly) {
            run(
                players,
                PlayerAction.createPacketEntity(
                    uuid = uuid,
                    entityType = entity.type,
                    x = worldX,
                    y = y,
                    z = worldZ,
                    yaw = yaw,
                    onHit = onHit,
                    onClick = onClick,
                ),
            )
        } else {
            run(
                players,
                WorldAction.createSpawn(
                    uuid = uuid,
                    entityType = entity.type,
                    x = worldX,
                    y = y,
                    z = worldZ,
                    yaw = yaw,
                    invisible = invisible,
                    onHit = onHit,
                    onClick = onClick,
                ),
            )
        }
        return entity
    }

    private suspend fun run(
        players: List<GamePlayer>,
        action: PlayerAction,
    ): Unit = run(players, ProbeAction.OnPlayerWrapper(action))

    private suspend fun run(
        players: List<GamePlayer>,
        action: WorldAction,
    ): Unit = run(players, ProbeAction.OnWorldWrapper(action))

    private suspend fun run(
        players: List<GamePlayer>,
        action: ProbeAction,
    ): Unit = attempt.probe(players, action)
}

/** A Minecraft id with its namespace: `stick` is `minecraft:stick`. */
internal fun String.id(): String = if (':' in substringBefore('[')) this else "minecraft:$this"
