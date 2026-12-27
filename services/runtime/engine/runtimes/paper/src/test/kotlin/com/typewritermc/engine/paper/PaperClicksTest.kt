package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.player.Hand
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import org.bukkit.block.Block
import org.bukkit.block.BlockFace
import org.bukkit.entity.Player
import org.bukkit.event.Event
import org.bukkit.event.block.Action
import org.bukkit.event.player.PlayerInteractEvent
import org.bukkit.inventory.EquipmentSlot
import java.time.Instant
import java.util.UUID

/** Paper raises an event for each hand the game tries a right click with, and the tries are one click. */
val PaperClicksTest by testSuite {
    val alex = loggedIn(UUID.fromString("ec561538-f3fd-461d-aff5-086b22154bce"), Instant.EPOCH)
    val steve = loggedIn(UUID.fromString("8667ba71-b85a-4004-af54-457a9734eed7"), Instant.EPOCH)

    fun click(
        hand: EquipmentSlot?,
        block: Block? = null,
        player: Player = alex,
        action: Action = if (block == null) Action.RIGHT_CLICK_AIR else Action.RIGHT_CLICK_BLOCK,
    ) = PlayerInteractEvent(player, action, null, block, BlockFace.UP, hand)

    test("a click on a block starts with the main hand, also when that hand is empty") {
        val clicks = PaperClicks()

        clicks.starts(click(EquipmentSlot.HAND, silentBlock()), mainHandEmpty = true) shouldBe true
        clicks.starts(click(EquipmentSlot.OFF_HAND, silentBlock()), mainHandEmpty = true) shouldBe false
    }

    test("a click in the air starts with the off hand only when the main hand is empty, since the game skips an empty hand") {
        val clicks = PaperClicks()

        clicks.starts(click(EquipmentSlot.OFF_HAND), mainHandEmpty = true) shouldBe true
        clicks.starts(click(EquipmentSlot.HAND), mainHandEmpty = false) shouldBe true
        clicks.starts(click(EquipmentSlot.OFF_HAND), mainHandEmpty = false) shouldBe false
    }

    test("denying a click also stops its off hand try, for that player and that click alone") {
        val clicks = PaperClicks()
        val first = click(EquipmentSlot.HAND, silentBlock())
        clicks.starts(first, mainHandEmpty = false) shouldBe true
        clicks.denied(first)

        val second = click(EquipmentSlot.OFF_HAND, silentBlock())
        clicks.starts(second, mainHandEmpty = false) shouldBe false
        second.isFullyCancelled shouldBe true
        val other = click(EquipmentSlot.OFF_HAND, silentBlock(), steve)
        clicks.starts(other, mainHandEmpty = false) shouldBe false
        other.isFullyCancelled shouldBe false

        clicks.starts(click(EquipmentSlot.HAND, silentBlock()), mainHandEmpty = false) shouldBe true
        val next = click(EquipmentSlot.OFF_HAND, silentBlock())
        clicks.starts(next, mainHandEmpty = false) shouldBe false
        next.isFullyCancelled shouldBe false
    }

    test("stepping on a block is no hand's click and leaves the click around it alone") {
        val clicks = PaperClicks()
        val first = click(EquipmentSlot.HAND, silentBlock())
        clicks.starts(first, mainHandEmpty = false) shouldBe true
        clicks.denied(first)

        clicks.starts(click(null, silentBlock(), action = Action.PHYSICAL), mainHandEmpty = false) shouldBe true

        val second = click(EquipmentSlot.OFF_HAND, silentBlock())
        clicks.starts(second, mainHandEmpty = false) shouldBe false
        second.isFullyCancelled shouldBe true
    }

    test("a click in the air counts as cancelled only once a plugin cancelled it, though Paper always says so") {
        val air = click(EquipmentSlot.HAND)
        air.useInteractedBlock() shouldBe Event.Result.DENY
        air.isFullyCancelled shouldBe false

        air.isCancelled = true

        air.isFullyCancelled shouldBe true
    }

    test("only the two hands are hands") {
        EquipmentSlot.HAND.typed shouldBe Hand.Main
        EquipmentSlot.OFF_HAND.typed shouldBe Hand.Off
        EquipmentSlot.HEAD.typed shouldBe null
    }
}
