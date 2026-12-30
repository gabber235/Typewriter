package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.item.CustomData
import com.typewritermc.engine.minecraft.item.CustomName
import com.typewritermc.engine.minecraft.item.FilledSlot
import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.item.Hands
import com.typewritermc.engine.minecraft.item.Inventory
import com.typewritermc.engine.minecraft.item.InventorySlot
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemDefaults
import com.typewritermc.engine.minecraft.item.ItemFormulas.customData
import com.typewritermc.engine.minecraft.item.ItemFormulas.text
import com.typewritermc.engine.minecraft.item.ItemFormulas.with
import com.typewritermc.engine.minecraft.item.ItemMismatch
import com.typewritermc.engine.minecraft.item.MaxStackSize
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.player.ActionResult
import com.typewritermc.engine.minecraft.player.TakeResult
import com.typewritermc.engine.minecraft.space.Location
import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.paper.item.InspectedStack
import com.typewritermc.engine.paper.item.ItemAdapters
import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.engine.paper.item.PaperStacks
import com.typewritermc.engine.paper.item.StackAdapter
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.papermc.paper.persistence.PersistentDataContainerView
import org.bukkit.Chunk
import org.bukkit.NamespacedKey
import org.bukkit.Server
import org.bukkit.entity.Player
import org.bukkit.inventory.ItemStack
import org.bukkit.inventory.PlayerInventory
import org.bukkit.plugin.Plugin
import java.util.concurrent.CompletableFuture
import org.bukkit.Location as BukkitLocation
import org.bukkit.World as BukkitWorld
import org.bukkit.entity.Item as DroppedItem

/** A stack of [item] without a server, of which one slot holds [size], and which an override can have [lent]. */
private class HeldStack(
    private val item: MinecraftItem,
    private val size: Int = 64,
    private val lent: Boolean = false,
) : ItemStack() {
    private var count = item.amount

    val now: MinecraftItem get() = item.withAmount(count)

    override fun getAmount(): Int = count

    override fun setAmount(amount: Int) {
        count = amount
    }

    override fun getMaxStackSize(): Int = size

    override fun isEmpty(): Boolean = false

    override fun isSimilar(stack: ItemStack?): Boolean = stack is HeldStack && stack.now.withAmount(count) == now

    override fun clone(): ItemStack = HeldStack(now, size, lent)

    override fun getPersistentDataContainer(): PersistentDataContainerView =
        standIn("item data") { method, _ -> if (method == "has") lent else throw UnsupportedOperationException(method) }

    override fun equals(other: Any?): Boolean = other is HeldStack && other.now == now && other.lent == lent

    override fun hashCode(): Int = now.hashCode()

    override fun toString(): String = now.toString()
}

/** An item of a plugin, whose stacks are made without a server. */
private data class Reward(
    val stack: MinecraftItem,
    val stackSize: Int = 64,
) : Item {
    override val amount: Int get() = stack.amount

    override fun withAmount(amount: Int): Reward = copy(stack = stack.withAmount(amount))
}

/** An item no plugin on the server makes. */
private data class Unknown(
    override val amount: Int = 1,
) : Item {
    override fun withAmount(amount: Int): Unknown = copy(amount = amount)
}

private val stone = MinecraftItem(ItemType.of("stone"))
private val paper = MinecraftItem(ItemType.of("paper"))
private val ticket = paper.with(CustomData(Nbt.Compound(mapOf("ticket" to Nbt.Text("ferry")))))
private val renamedTicket = ticket.with(CustomName(RichText("Mine")))
private val counterfeit = paper.with(CustomName(RichText("Ferry ticket")))

/** Stands for a stack with something Typewriter cannot read. */
private val unreadable = MinecraftItem(ItemType.of("written_book"))
private val LOST = listOf(ItemMismatch(listOf("minecraft:written_book_content"), "Typewriter cannot keep this component yet."))

private val isTicket: suspend (FoundItem) -> Boolean = { it.stack.customData?.text("ticket") == "ferry" }

private val pier = Location(World.of("overworld"), 4.0, 64.0, 4.0)

/** One player on a Paper of one world, who carries [held] by slot number. */
private class Carrier(
    vararg held: Pair<Int, MinecraftItem>,
) {
    var selected = 0
    var connected = true

    /** Whether an item stays in the world once it is dropped, which another plugin can prevent. */
    var keepsDrops = true

    /** Happens while a chunk loads. */
    var whileLoading: () -> Unit = {}

    /** What lies in the world, each with its x. */
    val dropped = mutableListOf<Pair<MinecraftItem, Double>>()

    private val slots = arrayOfNulls<HeldStack>(41).also { slots -> held.forEach { (slot, item) -> slots[slot] = HeldStack(item) } }
    private val world: BukkitWorld =
        standIn("overworld") { method, arguments ->
            when (method) {
                "getChunkAtAsync" -> {
                    whileLoading()
                    CompletableFuture.completedFuture(standIn<Chunk>("chunk") { asked, _ -> unanswered(asked) })
                }

                "dropItem" -> {
                    if (keepsDrops) dropped += (arguments[1] as HeldStack).now to (arguments[0] as BukkitLocation).x
                    standIn<DroppedItem>("dropped item") { asked, _ -> if (asked == "isInWorld") keepsDrops else unanswered(asked) }
                }

                else -> {
                    unanswered(method)
                }
            }
        }
    private val server: Server =
        standIn("server") { method, arguments ->
            when (method) {
                "isPrimaryThread" -> true
                "getWorld" -> world.takeIf { arguments[0] == NamespacedKey.minecraft("overworld") }
                else -> unanswered(method)
            }
        }
    private val plugin: Plugin = standIn("plugin") { method, _ -> if (method == "getServer") server else unanswered(method) }
    private val inventory: PlayerInventory =
        standIn("inventory") { method, arguments ->
            when (method) {
                "getItem" -> {
                    slots[arguments[0] as Int]
                }

                "setItem" -> {
                    slots[arguments[0] as Int] = arguments[1] as HeldStack?
                    null
                }

                "getStorageContents" -> {
                    slots.copyOf(36)
                }

                "getMaxStackSize" -> {
                    99
                }

                "getHeldItemSlot" -> {
                    selected
                }

                else -> {
                    unanswered(method)
                }
            }
        }
    private val player: Player =
        standIn("player") { method, _ ->
            when (method) {
                "getInventory" -> inventory
                "getLocation" -> BukkitLocation(world, 1.0, 64.0, 1.0)
                "getName" -> "alex"
                "isConnected" -> connected
                "isDead" -> false
                else -> unanswered(method)
            }
        }
    private val rewards =
        object : ItemAdapters {
            override val items = listOf(StackAdapter(Reward::class.java) { HeldStack(it.stack, it.stackSize) })
        }

    /** What the server gives every type by itself. */
    private var defaults = ItemDefaults()
    private val stacks =
        PaperStacks { stack ->
            val item = (stack as HeldStack).now
            if (item.type == unreadable.type) InspectedStack.Refused(LOST) else InspectedStack.Exact(FoundItem(item, defaults = defaults))
        }

    val items = PaperInventory(player, plugin, PaperItems(silentServer(), listOf(rewards)), stacks)

    val inventoryNow: Inventory get() = stacks.inventory(player)
    val handsNow: Hands? get() = stacks.hands(player)

    /** The server loads data packs that give every type [defaults], which changes no stack anybody holds. */
    fun reload(defaults: ItemDefaults) {
        this.defaults = defaults
        stacks.forget()
    }

    val carried: Map<Int, MinecraftItem>
        get() = slots.withIndex().mapNotNull { (slot, stack) -> stack?.let { slot to it.now } }.toMap()

    /** The player or another plugin changes [slot]. */
    fun change(
        slot: Int,
        to: MinecraftItem?,
    ) {
        slots[slot] = to?.let(::HeldStack)
    }

    /** An override shows [item] in [slot]. */
    fun lend(
        slot: Int,
        item: MinecraftItem,
    ) {
        slots[slot] = HeldStack(item, lent = true)
    }

    private fun unanswered(method: String): Nothing = throw UnsupportedOperationException("This Paper answers no $method")
}

private const val OFF_HAND = 40
private val SMALL_STACKS = ItemDefaults(setOf(MaxStackSize(16)))

private val NOT_ENOUGH = TakeResult.Refused("You do not have enough of the right item.")
private val UNRECOGNISED = TakeResult.Refused("Not every item could be recognised, so nothing was taken.")

val PaperInventoryTest by testSuite {
    test("a gift that fits only in part is refused whole, and empty armor slots are no room for it") {
        val rows = (0..34).associateWith { stone.withAmount(64) } + (35 to ticket.withAmount(60))
        val player = Carrier(*rows.toList().toTypedArray())

        player.items.give(Reward(ticket.withAmount(5))) shouldBe ActionResult.Refused("Your inventory is full.")
        player.carried shouldBe rows

        player.items.give(Reward(ticket.withAmount(4))) shouldBe ActionResult.Done
        player.carried shouldBe rows + (35 to ticket.withAmount(64))
    }

    test("an item the server cannot make changes nothing, wherever it was meant to go") {
        val player = Carrier(0 to ticket)
        val refused = ActionResult.Refused("This server cannot make that item.")

        player.items.give(Unknown()) shouldBe refused
        player.items.put(Unknown(), InventorySlot.Storage(0)) shouldBe refused
        player.items.drop(Unknown(), at = null) shouldBe refused
        player.carried shouldBe mapOf(0 to ticket)
        player.dropped.shouldBeEmpty()
    }

    test("a removal takes renamed genuine tickets over several slots and leaves the counterfeits") {
        val player = Carrier(3 to renamedTicket.withAmount(2), 5 to counterfeit.withAmount(20), OFF_HAND to ticket.withAmount(3))

        player.items.take(4, isTicket) shouldBe TakeResult.Taken(4)
        val left = mapOf(5 to counterfeit.withAmount(20), OFF_HAND to ticket)
        player.carried shouldBe left

        player.items.take(2, isTicket) shouldBe NOT_ENOUGH
        player.carried shouldBe left
    }

    test("an item that was swapped while the formula was asked is asked about itself") {
        val player = Carrier(0 to ticket.withAmount(5))
        val asked = mutableListOf<MinecraftItem>()

        player.items.take(5) {
            asked += it.stack
            player.change(0, stone.withAmount(5))
            isTicket(it)
        } shouldBe NOT_ENOUGH
        asked shouldContainExactly listOf(ticket.withAmount(5), stone.withAmount(5))
        player.carried shouldBe mapOf(0 to stone.withAmount(5))
    }

    test("an item that was moved while the formula was asked is taken from where it is now") {
        val player = Carrier(0 to ticket.withAmount(5))

        player.items.take(2) {
            player.change(0, null)
            player.change(9, ticket.withAmount(5))
            isTicket(it)
        } shouldBe TakeResult.Taken(2)
        player.carried shouldBe mapOf(9 to ticket.withAmount(3))
    }

    test("a reload changes what an untouched item is, in the inventory and in the hands") {
        val player = Carrier(0 to ticket)
        player.inventoryNow shouldBe Inventory(listOf(FilledSlot(InventorySlot.Storage(0), FoundItem(ticket))))
        player.handsNow shouldBe Hands(FoundItem(ticket), null)

        player.reload(SMALL_STACKS)
        val reloaded = FoundItem(ticket, defaults = SMALL_STACKS)
        player.inventoryNow shouldBe Inventory(listOf(FilledSlot(InventorySlot.Storage(0), reloaded)))
        player.handsNow shouldBe Hands(reloaded, null)
    }

    test("a reload while the formula was asked has it asked again, and the answer from before takes nothing") {
        val player = Carrier(0 to ticket)
        val asked = mutableListOf<ItemDefaults>()

        player.items.take(1) {
            asked += it.defaults
            player.reload(SMALL_STACKS)
            it.defaults != SMALL_STACKS
        } shouldBe NOT_ENOUGH
        asked shouldContainExactly listOf(ItemDefaults(), SMALL_STACKS)
        player.carried shouldBe mapOf(0 to ticket)
    }

    test("items that never stop changing are left alone") {
        val player = Carrier(0 to ticket)

        player.items.take(1) {
            player.change(0, it.stack.withAmount(it.stack.amount + 1))
            true
        } shouldBe TakeResult.Refused("Your items keep changing. Try again.")
        player.carried.keys shouldBe setOf(0)
    }

    test("an unreadable item is never taken, and is named as the reason only when it could have made up the amount") {
        val held = mapOf(0 to unreadable.withAmount(4), 1 to ticket.withAmount(2))
        val player = Carrier(*held.toList().toTypedArray())

        player.items.take(3) { true } shouldBe UNRECOGNISED
        player.items.takeFrom(InventorySlot.Storage(0), amount = null) { true } shouldBe UNRECOGNISED
        player.items.take(7) { true } shouldBe NOT_ENOUGH
        player.carried shouldBe held

        player.items.take(2) { true } shouldBe TakeResult.Taken(2)
        player.carried shouldBe mapOf(0 to unreadable.withAmount(4))
    }

    test("a removal from one slot says what is wrong with that slot, and never looks in another") {
        val held = mapOf(0 to ticket.withAmount(3), 1 to counterfeit, 2 to ticket.withAmount(60))
        val player = Carrier(*held.toList().toTypedArray())

        player.items.takeFrom(InventorySlot.OffHand, 1, isTicket) shouldBe TakeResult.Refused("There is nothing in that slot.")
        player.items.takeFrom(InventorySlot.Storage(1), 1, isTicket) shouldBe
            TakeResult.Refused("The item in that slot is not the right one.")
        player.items.takeFrom(InventorySlot.Storage(0), 4, isTicket) shouldBe
            TakeResult.Refused("That slot holds only 3 of the right item.")
        player.carried shouldBe held
    }

    test("an item an override lent is never taken, alone or beside the player's own") {
        val player = Carrier(1 to ticket.withAmount(2))
        player.lend(0, ticket.withAmount(5))

        player.items.take(3, isTicket) shouldBe NOT_ENOUGH
        player.items.takeFrom(InventorySlot.Storage(0), 1, isTicket) shouldBe TakeResult.Refused("There is nothing in that slot.")
        player.items.take(2, isTicket) shouldBe TakeResult.Taken(2)
        player.carried shouldBe mapOf(0 to ticket.withAmount(5))
    }

    test("a removal from one slot takes its amount, or the whole stack without one") {
        val player = Carrier(0 to ticket.withAmount(3), 2 to ticket.withAmount(60))
        player.selected = 2

        player.items.takeFrom(InventorySlot.MainHand, 10, isTicket) shouldBe TakeResult.Taken(10)
        player.items.takeFrom(InventorySlot.Storage(0), amount = null, isTicket) shouldBe TakeResult.Taken(3)
        player.carried shouldBe mapOf(2 to ticket.withAmount(50))
    }

    test("an item is put in place of what a slot holds, unless one slot cannot hold that many") {
        val player = Carrier(OFF_HAND to stone)

        player.items.put(Reward(ticket.withAmount(2), stackSize = 1), InventorySlot.OffHand) shouldBe
            ActionResult.Refused("One slot holds at most 1 of that item.")
        player.carried shouldBe mapOf(OFF_HAND to stone)

        player.items.put(Reward(ticket.withAmount(2)), InventorySlot.OffHand) shouldBe ActionResult.Done
        player.carried shouldBe mapOf(OFF_HAND to ticket.withAmount(2))
    }

    test("an item drops at its place, or where the player stands without one") {
        val player = Carrier()

        player.items.drop(Reward(ticket), pier) shouldBe ActionResult.Done
        player.items.drop(Reward(stone), at = null) shouldBe ActionResult.Done
        player.dropped shouldContainExactly listOf(ticket to 4.0, stone to 1.0)
    }

    test("a drop says so when its world is not here or something stops it") {
        val player = Carrier()

        player.items.drop(Reward(ticket), pier.copy(world = World.of("the_nether"))) shouldBe
            ActionResult.Refused("That place is not on this server.")
        player.keepsDrops = false
        player.items.drop(Reward(ticket), pier) shouldBe ActionResult.Refused("Something stopped the item from dropping.")
        player.dropped.shouldBeEmpty()
    }

    test("nothing changes for a player who leaves, also while a formula is asked or a chunk loads") {
        val asked = Carrier(0 to ticket)
        asked.items.take(1) {
            asked.connected = false
            true
        } shouldBe TakeResult.Refused(GONE.message)
        asked.items.give(Reward(ticket)) shouldBe GONE
        asked.items.put(Reward(stone), InventorySlot.MainHand) shouldBe GONE
        asked.carried shouldBe mapOf(0 to ticket)

        val dropping = Carrier()
        dropping.whileLoading = { dropping.connected = false }
        dropping.items.drop(Reward(ticket), pier) shouldBe GONE
        dropping.dropped.shouldBeEmpty()
    }
}
