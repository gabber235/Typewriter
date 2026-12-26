package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.item.Container
import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.ItemFormulas.with
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.Weapon
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.seconds

val GamesTest by testSuite {
    val weapon = Weapon(itemDamagePerAttack = 1, disableBlockingFor = 5.seconds)
    val sword = MinecraftItem(ItemType.of("iron_sword")).with(weapon)

    test("an item a release cannot keep says which part, also inside another item") {
        val chest = MinecraftItem(ItemType.of("chest")).with(Container(mapOf(4 to sword)))

        versionProblem(sword, GameVersion(1, 21, 4)) shouldBe "minecraft:weapon: It needs Minecraft 1.21.5 or newer."
        versionProblem(chest, GameVersion(1, 21, 4)) shouldBe
            "minecraft:container: 4: minecraft:weapon: It needs Minecraft 1.21.5 or newer."
        versionProblem(sword, GameVersion(1, 21, 5)) shouldBe null
    }

    test("a server on a snapshot cannot tell its release, which is not the same as having none") {
        val engine = Engine(EngineId("dungeons"))

        Games.facts(GameReport(engine, GameVersion(26, 1))) shouldBe mapOf(engine to GameFacts(GameVersion(26, 1)))
        Games.facts(GameReport(engine, null)) shouldBe null
    }
}
