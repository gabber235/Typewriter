package com.typewritermc.region.entries.event

import com.typewritermc.core.utils.point.Position
import com.typewritermc.engine.paper.utils.toPosition
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import org.bukkit.Location
import org.mockbukkit.mockbukkit.MockBukkit
import org.mockbukkit.mockbukkit.ServerMock
import org.mockbukkit.mockbukkit.entity.PlayerMock

class CarriedEventContextSpec : FunSpec() {
    private lateinit var server: ServerMock
    private lateinit var alice: PlayerMock

    init {
        beforeSpec {
            server = MockBukkit.mock()
            val world = server.addSimpleWorld("context-world")
            alice = server.addPlayer("alice")
            alice.teleport(Location(world, 3.0, 64.0, -2.0))
        }

        afterSpec {
            MockBukkit.unmock()
        }

        test("the crossing context names the carrier") {
            val entry = RegionEnterEventEntry(id = "enter")
            val context = entry.crossingContext(alice)
            context.get<String>(entry, RegionEventContextKeys.CARRIER_NAME) shouldBe alice.name
            context.get<Position>(entry, RegionEventContextKeys.CARRIER_POSITION) shouldBe alice.location.toPosition()
        }

        test("a normal region's crossing context has no carrier keys") {
            val entry = RegionEnterEventEntry(id = "enter")
            entry.crossingContext(null).get<String>(entry, RegionEventContextKeys.CARRIER_NAME) shouldBe null
        }
    }
}
