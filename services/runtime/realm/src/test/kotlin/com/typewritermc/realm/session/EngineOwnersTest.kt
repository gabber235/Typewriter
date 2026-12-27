package com.typewritermc.realm.session

import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe

private fun owners(attached: Map<String, String>?) = EngineOwners({ attached }) { (it as Engine).id.value }

val EngineOwnersTest by testSuite {
    test("a service speaks for the engines it runs, for no other service's engine and for nobody under an unknown name") {
        val owners = owners(mapOf("survival" to "survival_host", "panel" to "realm_host"))

        owners.sender("survival_host", "survival") shouldBe Sender.Listed(Engine(EngineId("survival")))
        owners.sender("realm_host", "survival") shouldBe Sender.Impostor
        owners.sender("realm_host", "gone") shouldBe Sender.Unlisted
    }

    test("a service may end what is stored for its own engine and for players, but not for another service's engine") {
        val owners = owners(mapOf("survival" to "survival_host"))

        owners.foreign("survival_host", "survival") shouldBe false
        owners.foreign("realm_host", "survival") shouldBe true
        owners.foreign("realm_host", "player") shouldBe false
    }

    test("nothing is decided while the topology is unknown") {
        shouldThrow<IllegalStateException> { owners(null).sender("survival_host", "survival") }.message shouldBe
            "The engines of this realm are not known yet"
    }
}
