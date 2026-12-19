package com.typewritermc.utils

import com.typewritermc.engine.paper.utils.FLOATING_KICK_GRACE_TICKS
import com.typewritermc.engine.paper.utils.FloatingKickGuard
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import io.mockk.every
import io.mockk.mockk
import net.kyori.adventure.text.Component
import org.bukkit.entity.Player
import org.bukkit.event.player.PlayerKickEvent
import org.bukkit.event.player.PlayerKickEvent.Cause
import org.bukkit.event.player.PlayerQuitEvent
import java.util.UUID

class FloatingKickGuardSpec : FunSpec({
    var tick = 0
    lateinit var guard: FloatingKickGuard
    lateinit var player: Player

    beforeTest {
        tick = 1000
        guard = FloatingKickGuard { tick }
        player = mockk()
        every { player.uniqueId } returns UUID.randomUUID()
    }

    fun isKicked(kicked: Player = player, cause: Cause = Cause.FLYING_PLAYER): Boolean {
        val event = PlayerKickEvent(kicked, Component.empty(), Component.empty(), cause)
        guard.onKick(event)
        return !event.isCancelled
    }

    test("a player nobody holds is kicked for floating") {
        isKicked() shouldBe true
    }

    test("a held player is only kept from floating kicks") {
        guard.hold(player)

        isKicked() shouldBe false
        isKicked(cause = Cause.PLUGIN) shouldBe true
    }

    test("holding a player leaves others to be kicked") {
        guard.hold(player)
        val other = mockk<Player>()
        every { other.uniqueId } returns UUID.randomUUID()

        isKicked(other) shouldBe true
    }

    test("a released player is kept until the grace has passed") {
        guard.hold(player).release()

        isKicked() shouldBe false
        tick += FLOATING_KICK_GRACE_TICKS
        isKicked() shouldBe false
        tick++
        isKicked() shouldBe true
    }

    test("releasing one hold leaves the other in place") {
        val first = guard.hold(player)
        guard.hold(player)
        first.release()
        tick += FLOATING_KICK_GRACE_TICKS + 1

        isKicked() shouldBe false
    }

    test("releasing a hold twice does not extend the grace") {
        val hold = guard.hold(player)
        hold.release()
        tick += FLOATING_KICK_GRACE_TICKS + 1
        hold.release()

        isKicked() shouldBe true
    }

    test("a hold released after the player quit leaves nothing behind") {
        val hold = guard.hold(player)
        guard.onQuit(PlayerQuitEvent(player, Component.empty(), PlayerQuitEvent.QuitReason.DISCONNECTED))
        hold.release()

        isKicked() shouldBe true
    }
})
