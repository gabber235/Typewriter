package com.typewritermc.engine.paper

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.papermc.paper.persistence.PersistentDataContainerView
import net.kyori.adventure.text.Component
import org.bukkit.NamespacedKey
import org.bukkit.damage.DamageSource
import org.bukkit.entity.Player
import org.bukkit.event.entity.PlayerDeathEvent
import org.bukkit.inventory.ItemStack
import org.bukkit.persistence.PersistentDataContainer

/** An item without a server, which an override can have [lent]. */
private class Thing(
    val name: String,
    private val lent: Boolean = false,
) : ItemStack() {
    override fun isEmpty(): Boolean = false

    override fun getPersistentDataContainer(): PersistentDataContainerView =
        standIn("item data") { method, _ -> if (method == "has") lent else throw UnsupportedOperationException(method) }

    override fun equals(other: Any?): Boolean = other is Thing && other.name == name

    override fun hashCode(): Int = name.hashCode()

    override fun toString(): String = name
}

private val sword = Thing("sword")
private val compass = Thing("compass", lent = true)

/** A player who was lent a compass in the first slot, over the sword they have there. */
private class Lent {
    private val kept = mutableMapOf<Any?, Any?>(NamespacedKey("typewriter", "own_slot_0") to sword.name.encodeToByteArray())
    private val data =
        standIn<PersistentDataContainer>("player data") { method, arguments ->
            when (method) {
                "get" -> kept[arguments[0]]
                "set" -> null.also { kept[arguments[0]] = arguments[2] }
                else -> throw UnsupportedOperationException(method)
            }
        }
    private val player =
        standIn<Player>("player") { method, _ ->
            if (method == "getPersistentDataContainer") data else throw UnsupportedOperationException(method)
        }
    private val source = standIn<DamageSource>("damage") { method, _ -> throw UnsupportedOperationException(method) }
    private val deaths = OwnDrops { bytes -> bytes.takeIf { it.isNotEmpty() }?.let { Thing(it.decodeToString()) } }

    /** What the player gets back when the override ends, or null for an empty slot. */
    val own: String? get() = (kept.values.single() as ByteArray).decodeToString().ifEmpty { null }

    /** The player dies while [another] plugin listens, which leaves these drops. */
    fun die(another: PlayerDeathEvent.() -> Unit = {}): List<ItemStack> {
        val death = PlayerDeathEvent(player, source, mutableListOf<ItemStack>(compass), 0, Component.empty(), true)
        deaths.offer(death)
        death.another()
        deaths.settle(death)
        return death.drops
    }
}

/** What becomes of a player's own item when they die while an override shows another one. */
val PaperOwnHotbarTest by testSuite {
    test("a player who dies drops their own item and not the lent one, once") {
        val alex = Lent()

        alex.die() shouldContainExactly listOf(sword)
        alex.own shouldBe null
        alex.die().shouldBeEmpty()
    }

    test("a player keeps their own item when another plugin stops the death or keeps the inventory") {
        val ways =
            listOf<PlayerDeathEvent.() -> Unit>(
                { isCancelled = true },
                {
                    keepInventory = true
                    drops.clear()
                },
            )
        for (way in ways) {
            val alex = Lent()
            alex.die(way)
            alex.own shouldBe "sword"
        }
    }

    test("an item another plugin has the game keep is not given back a second time") {
        val alex = Lent()
        val drops =
            alex.die {
                drops.remove(sword)
                itemsToKeep += sword
            }
        drops.shouldBeEmpty()
        alex.own shouldBe null
    }
}
