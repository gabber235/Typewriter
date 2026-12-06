package com.typewritermc.region.entries.display

import com.typewritermc.core.utils.point.Position
import com.typewritermc.core.utils.point.World
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.shouldBe
import it.unimi.dsi.fastutil.longs.LongOpenHashSet
import it.unimi.dsi.fastutil.objects.ObjectOpenHashSet
import org.bukkit.Material

class OverlappingWallsSpec : FunSpec({
    fun block(x: Int) = Position(World("w"), x.toDouble(), 64.0, 0.0, 0f, 0f)

    fun wall(material: Material, worldId: String?, vararg xs: Int) = CachedBlocks(
        transformHash = 0,
        window = null,
        material = material,
        density = 1.0,
        sent = ObjectOpenHashSet(xs.map(::block)),
        sentKeys = LongOpenHashSet(),
        worldId = worldId,
    )

    test("a block another instance's wall still covers is shown as that wall") {
        val other = wall(Material.STONE, "w", 1, 2)
        coveringMaterial(block(2), "w", listOf(other)) shouldBe Material.STONE
    }

    test("a block only the leaving instance covered is restored") {
        val other = wall(Material.STONE, "w", 1, 2)
        coveringMaterial(block(5), "w", listOf(other)) shouldBe null
    }

    test("a wall in another world covers nothing") {
        val other = wall(Material.STONE, "elsewhere", 2)
        coveringMaterial(block(2), "w", listOf(other)) shouldBe null
    }

    test("with no other instance every block is restored") {
        coveringMaterial(block(2), "w", emptyList()) shouldBe null
    }
})
