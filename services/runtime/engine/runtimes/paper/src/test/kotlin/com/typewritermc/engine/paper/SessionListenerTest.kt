package com.typewritermc.engine.paper

import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.engine.paper.item.PaperStacks
import com.typewritermc.events.RuleAnswer
import com.typewritermc.identity.minecraftSession
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import net.kyori.adventure.text.Component
import org.bukkit.event.player.PlayerJoinEvent
import org.bukkit.event.player.PlayerQuitEvent
import java.time.Instant
import java.util.UUID

val SessionListenerTest by testSuite {
    val steve = UUID.fromString("8667ba71-b85a-4004-af54-457a9734eed7")
    val alex = UUID.fromString("ec561538-f3fd-461d-aff5-086b22154bce")
    val login = Instant.parse("2026-12-12T10:15:30Z")

    test("session observers see the new provider snapshot before projecting source demand") {
        val listener = SessionListener(silentPlugin())
        val items = PaperItems(silentServer(), emptyList())
        lateinit var provider: PaperProtagonists
        val states = mutableListOf<RuleAnswer<String>>()
        listener
            .observe { sessions ->
                if (sessions.isNotEmpty()) {
                    states += provider.state.value
                }
            }.use {
                provider = PaperProtagonists(silentPlugin(), listener, items, PaperStacks(items))
                listener.connect(minecraftSession(steve), login)

                states shouldBe listOf(provider.state.value)
            }
    }

    test("a player who joins is a session of the Minecraft protagonist of its UUID, since the instant it logged in") {
        val listener = SessionListener(silentPlugin())

        listener.onJoin(PlayerJoinEvent(loggedIn(steve, login), Component.empty()))

        listener.sessions shouldBe mapOf(minecraftSession(steve) to login)
    }

    test("a player who quits is no session any more, and every other player keeps theirs") {
        val listener = SessionListener(silentPlugin())
        listener.onJoin(PlayerJoinEvent(loggedIn(steve, login), Component.empty()))
        listener.onJoin(PlayerJoinEvent(loggedIn(alex, login), Component.empty()))

        listener.onQuit(PlayerQuitEvent(loggedIn(steve, login), Component.empty(), PlayerQuitEvent.QuitReason.DISCONNECTED))

        listener.sessions shouldBe mapOf(minecraftSession(alex) to login)
    }

    test("a player who rejoins is the same session, since its new login") {
        val listener = SessionListener(silentPlugin())
        val again = login.plusSeconds(90)
        listener.onJoin(PlayerJoinEvent(loggedIn(steve, login), Component.empty()))
        listener.onQuit(PlayerQuitEvent(loggedIn(steve, login), Component.empty(), PlayerQuitEvent.QuitReason.DISCONNECTED))

        listener.onJoin(PlayerJoinEvent(loggedIn(steve, again), Component.empty()))

        listener.sessions shouldBe mapOf(minecraftSession(steve) to again)
    }
}
