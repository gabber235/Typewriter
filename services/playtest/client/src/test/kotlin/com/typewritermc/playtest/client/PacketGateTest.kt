package com.typewritermc.playtest.client

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import java.util.ArrayDeque

val PacketGateTest by testSuite {
    test("packets Paper sent after a step ping wait until the client ran that ping's tick, however many arrived at once") {
        val gate = PacketGate()
        // Paper ended tick 5, then a chain sent a line: both arrived before the client handled either.
        val queue = ArrayDeque(listOf("ping 5", "line after 5", "ping 6", "line after 6"))
        val handled = mutableListOf<String>()
        val handle = { packet: String ->
            handled += packet
            if (packet.startsWith("ping")) gate.stepPinged()
        }

        gate.drain(queue, handle)
        val beforeTick5 = handled.toList()
        gate.tickRan()
        gate.drain(queue, handle)
        val beforeTick6 = handled.toList()
        gate.tickRan()
        gate.drain(queue, handle)

        beforeTick5 shouldBe listOf("ping 5")
        beforeTick6 shouldBe listOf("ping 5", "line after 5", "ping 6")
        handled shouldBe listOf("ping 5", "line after 5", "ping 6", "line after 6")
    }

    test("a client that left its Paper holds no packet for a tick it will never run") {
        val gate = PacketGate()
        gate.stepPinged()

        gate.left()

        gate.holds() shouldBe false
    }
}
