package com.typewritermc.engine.minecraft.key

import com.typewritermc.engine.minecraft.space.World
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe

val MinecraftKeysTest by testSuite {
    test("every kind of key gives one value for the short and the full spelling, and keeps a custom namespace") {
        MinecraftKeys.all.forEach { kind ->
            withClue(kind.label) {
                kind.of("some/thing_1") shouldBe kind.of("minecraft:some/thing_1")
                kind.of("mypack:thing") shouldNotBe kind.of("thing")
            }
        }
    }

    test("every kind of key refuses what Minecraft would refuse") {
        MinecraftKeys.all.forEach { kind ->
            listOf("", "Diamond", "a:b:c", ":diamond", "mypack:", "my pack:diamond").forEach { written ->
                withClue("${kind.label} `$written`") { shouldThrow<IllegalArgumentException> { kind.of(written) } }
            }
        }
    }

    test("a key is only ever held under its full spelling, and the refusal names what was expected") {
        shouldThrow<IllegalArgumentException> { ItemType("diamond") }.message shouldBe
            "`diamond` is not a full item type key such as `minecraft:diamond`."
        shouldThrow<IllegalArgumentException> { ItemType.of("Diamond") }.message shouldBe
            "`Diamond` is not an item type key. Write one such as `minecraft:diamond`, in lower case."
    }

    test("a block and an item with the same spelling stay different values") {
        val item: Any = ItemType.of("stone")
        val block: Any = BlockType.of("stone")
        item shouldNotBe block
    }

    test("a tag may be written with the hash Minecraft puts before it") {
        ItemTag.of("#logs") shouldBe ItemTag("minecraft:logs")
        BlockTag.of("#mypack:ores") shouldBe BlockTag("mypack:ores")
        shouldThrow<IllegalArgumentException> { ItemType.of("#logs") }
    }

    test("only keys a resource pack can add are open to values no server knows") {
        MinecraftKeys.all.filter { it.open } shouldContainExactlyInAnyOrder
            listOf(SoundEvent, Font, ItemModel, EquipmentModel, WaypointStyle, NamespacedKey)
    }

    test("a formula writes each kind under a name of its own") {
        MinecraftKeys.all
            .map { it.literal }
            .distinct()
            .size shouldBe MinecraftKeys.all.size
        MinecraftKeys.all
            .map { it.type }
            .distinct()
            .size shouldBe MinecraftKeys.all.size
        listOf(BlockType, ItemType, SoundEvent, PotionEffectType, JukeboxSong, BlockTag, World).map { it.literal } shouldBe
            listOf("block", "item", "sound", "potionEffect", "jukeboxSong", "blockTag", "world")
        BlockType.type shouldBe BlockType::class
    }

    test("no two kinds share a name, and worlds are one of them") {
        MinecraftKeys.all
            .map { it.label }
            .distinct()
            .size shouldBe MinecraftKeys.all.size
        MinecraftKeys.all.contains(World) shouldBe true
    }
}
