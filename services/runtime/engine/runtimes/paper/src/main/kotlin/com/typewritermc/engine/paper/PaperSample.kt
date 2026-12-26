package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.item.ItemMismatch
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.paper.item.CopiedItem
import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.engine.paper.item.PaperStacks
import com.typewritermc.events.EventReason
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.ruleState
import com.typewritermc.identity.Protagonist
import org.bukkit.entity.Player
import org.bukkit.inventory.EquipmentSlot
import org.bukkit.inventory.ItemStack
import org.bukkit.plugin.Plugin
import kotlin.reflect.typeOf

/** What a look at a player gave: a [Value], or the reason there is none, which a panel can show. */
sealed interface Sampled<out Value> {
    data class Found<Value>(
        val value: Value,
    ) : Sampled<Value>

    data class Missing(
        val reason: EventReason,
    ) : Sampled<Nothing>
}

/**
 * Copies what an online player has or sees now, for an event that fills a field with it. Any thread may ask: each look runs
 * on the thread that owns the player, so everything one look gives belongs to the same moment. It changes nothing.
 */
class PaperSample internal constructor(
    private val player: Player,
    private val state: PaperPlayerState,
    private val plugin: Plugin,
    private val items: PaperItems,
) {
    /** What [look] finds, or [missing] when it finds nothing. */
    suspend fun <Value : Any> of(
        missing: EventReason,
        look: PaperPlayerState.() -> Value?,
    ): Sampled<Value> = onPlayer { state.look()?.let { Sampled.Found(it) } ?: Sampled.Missing(missing) }

    /** An exact copy of the item in [slot]. An item Typewriter would lose a part of is refused with what it would lose. */
    suspend fun item(slot: EquipmentSlot): Sampled<MinecraftItem> = copied(slot, items::copy)

    /** As [item], with everything the server gives the type of the item written out. */
    suspend fun itemWithDefaults(slot: EquipmentSlot): Sampled<MinecraftItem> = copied(slot, items::copyWithDefaults)

    private suspend fun copied(
        slot: EquipmentSlot,
        copy: (ItemStack) -> CopiedItem,
    ): Sampled<MinecraftItem> =
        onPlayer {
            val stack = player.inventory.getItem(slot)
            if (stack.isEmpty) return@onPlayer Sampled.Missing(EMPTY_HAND)
            when (val copied = copy(stack)) {
                is CopiedItem.Exact -> Sampled.Found(copied.item)
                is CopiedItem.Refused -> Sampled.Missing(lossy(copied.problems))
            }
        }

    private suspend fun <Value> onPlayer(look: () -> Sampled<Value>): Sampled<Value> =
        plugin.onMainThread { if (player.isConnected) look() else Sampled.Missing(LEFT) }

    private companion object {
        val LEFT = EventReason("player_left", "The player left the server.")
        val EMPTY_HAND = EventReason("empty_hand", "The player holds nothing there.")
    }
}

/** Why an item was not copied: every part a copy would lose, the first few in full. */
internal fun lossy(problems: List<ItemMismatch>): EventReason {
    val shown = problems.take(SHOWN_PROBLEMS).joinToString(" ") { (it.path + it.reason).joinToString(": ") }
    val more = problems.size - SHOWN_PROBLEMS
    return EventReason("item_not_copied", "This item cannot be copied exactly. $shown${if (more > 0) " And $more more." else ""}")
}

private const val SHOWN_PROBLEMS = 3

/** Finds the online player of a Minecraft protagonist to copy from. */
class PaperSamples(
    private val plugin: Plugin,
    private val online: SessionListener,
    private val items: PaperItems,
    private val stacks: PaperStacks,
) : RuleProvider {
    override val id = "typewriter.paper.sample"
    override val inputs = listOf(RuleInput("protagonist", typeOf<Protagonist>()))
    override val result = typeOf<PaperSample>()
    override val sampled = true

    override val state = online.snapshots.ruleState { RuleAnswer.Ready(it.token) }

    override fun peek(values: List<Any?>) = RuleAnswer.Ready(find(values.single() as Protagonist))

    override suspend fun resolve(values: List<Any?>): PaperSample? = find(values.single() as Protagonist)

    private fun find(identity: Protagonist): PaperSample? =
        online.player(plugin, identity)?.let { PaperSample(it, PaperPlayerState(it, stacks), plugin, items) }
}
