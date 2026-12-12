package com.typewritermc.identity

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import java.util.UUID

val IdentitiesTest by testSuite {
    test("a Minecraft player's session is its UUID's Minecraft principal, named by the UUID, so a rejoin continues it") {
        val uuid = UUID.fromString("8d6c0f3a-1b2e-4c5d-9e8f-0a1b2c3d4e5f")

        minecraftSession(uuid) shouldBe
            Session(
                Protagonist(PrincipalId("minecraft", "8d6c0f3a-1b2e-4c5d-9e8f-0a1b2c3d4e5f")),
                SessionId("8d6c0f3a-1b2e-4c5d-9e8f-0a1b2c3d4e5f"),
            )
    }
}
