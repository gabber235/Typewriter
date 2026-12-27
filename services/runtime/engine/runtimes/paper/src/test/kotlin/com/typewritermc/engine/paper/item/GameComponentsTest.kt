package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.AccountId
import com.typewritermc.engine.minecraft.item.BlockPredicate
import com.typewritermc.engine.minecraft.item.BookContent
import com.typewritermc.engine.minecraft.item.BookPage
import com.typewritermc.engine.minecraft.item.CanBreak
import com.typewritermc.engine.minecraft.item.ComponentTest
import com.typewritermc.engine.minecraft.item.Consumable
import com.typewritermc.engine.minecraft.item.DamageResistant
import com.typewritermc.engine.minecraft.item.DamageTypeGroup
import com.typewritermc.engine.minecraft.item.Enchantments
import com.typewritermc.engine.minecraft.item.EquipmentSlot
import com.typewritermc.engine.minecraft.item.Equippable
import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.HeadProfile
import com.typewritermc.engine.minecraft.item.ItemComponent
import com.typewritermc.engine.minecraft.item.ItemFormulas.with
import com.typewritermc.engine.minecraft.item.ItemMismatch
import com.typewritermc.engine.minecraft.item.ItemPredicate
import com.typewritermc.engine.minecraft.item.ItemSound
import com.typewritermc.engine.minecraft.item.ItemTypeGroup
import com.typewritermc.engine.minecraft.item.Lock
import com.typewritermc.engine.minecraft.item.LodestoneTracker
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.item.PotDecorations
import com.typewritermc.engine.minecraft.item.PotionContents
import com.typewritermc.engine.minecraft.item.PotionGroup
import com.typewritermc.engine.minecraft.item.Repairable
import com.typewritermc.engine.minecraft.item.SavedEntity
import com.typewritermc.engine.minecraft.item.SpawnedEntity
import com.typewritermc.engine.minecraft.item.StatusEffect
import com.typewritermc.engine.minecraft.item.UseAnimation
import com.typewritermc.engine.minecraft.item.WholeRange
import com.typewritermc.engine.minecraft.key.DamageType
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.EntityType
import com.typewritermc.engine.minecraft.key.ItemTag
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.key.Potion
import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.engine.minecraft.key.SoundEvent
import com.typewritermc.engine.minecraft.space.BlockLocation
import com.typewritermc.engine.minecraft.space.World
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.maps.shouldNotContainKey
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.seconds

private val stone = MinecraftItem(ItemType.of("stone"))
private val bread = MinecraftItem(ItemType.of("bread"))

private fun ItemTranslator.tagOf(component: ItemComponent): Nbt = components(stone.with(component)).getValue(component.address().type.key)

private fun ItemTranslator.read(
    name: String,
    tag: Nbt,
): MinecraftItem = read(stack("stone", name to tag))

private fun ItemTranslator.refusal(component: ItemComponent): ItemMismatch =
    shouldThrow<Unfaithful> { tags(stone.with(component)) }.problems.single()

private fun texts(vararg values: String): Nbt = Nbt.Items(values.map(Nbt::Text))

/** The tags of the generated adapters against what the game itself saves, where a round trip alone could hide a mistake. */
val GameComponentsTest by testSuite {
    val old = ItemTranslator(OLD_SERVER)
    val new = ItemTranslator(NEW_SERVER)

    test("holding a trident has the name each release gives it") {
        fun animation(translator: ItemTranslator) =
            (translator.tagOf(Consumable(animation = UseAnimation.Trident)) as Nbt.Compound).values["animation"]

        animation(old) shouldBe Nbt.Text("spear")
        animation(new) shouldBe Nbt.Text("trident")
    }

    test("a field a release does not have yet is left out, and refused once it says something") {
        val hat = Equippable(slot = EquipmentSlot.Head)
        (old.tagOf(hat) as Nbt.Compound).values shouldNotContainKey "equip_on_interact"
        (new.tagOf(hat) as Nbt.Compound).values["equip_on_interact"] shouldBe Nbt.ByteValue(0)
        old.refusal(hat.copy(equipOnInteract = true)) shouldBe
            ItemMismatch(listOf("minecraft:equippable"), "The equip on interact needs Minecraft 1.21.5 or newer.")
    }

    test("a group that could only name a tag refuses single keys on that release") {
        val lava = DamageResistant(DamageTypeGroup.Listed(listOf(DamageType.of("lava"))))
        old.refusal(lava) shouldBe
            ItemMismatch(listOf("minecraft:damage_resistant"), "Before Minecraft 26.1 the types can only be a tag.")
        new.tagOf(lava) shouldBe record("types" to texts("minecraft:lava"))
    }

    test("a group reads a tag, one key and several keys") {
        fun items(tag: Nbt) = new.read("repairable", record("items" to tag))

        items(Nbt.Text("#minecraft:planks")) shouldBe stone.with(Repairable(ItemTypeGroup.Tagged(ItemTag.of("planks"))))
        items(Nbt.Text("minecraft:stick")) shouldBe stone.with(Repairable(ItemTypeGroup.Listed(listOf(ItemType.of("stick")))))
        items(texts("minecraft:stick", "minecraft:clay")) shouldBe
            stone.with(Repairable(ItemTypeGroup.Listed(listOf(ItemType.of("stick"), ItemType.of("clay")))))
    }

    test("a server may word what it kept in another way") {
        val sent = new.tags(stone.with(Repairable(ItemTypeGroup.Listed(listOf(ItemType.of("stick"))))))
        new.requireKept(sent, stack("stone", "repairable" to record("items" to Nbt.Text("minecraft:stick"))), new::tags)

        val other = stack("stone", "repairable" to record("items" to Nbt.Text("minecraft:clay")))
        shouldThrow<Unfaithful> { new.requireKept(sent, other, new::tags) }.problems shouldBe
            listOf(ItemMismatch(listOf("minecraft:repairable"), "The server changed this."))
    }

    test("a potion test was only its potions before 26.3") {
        val lock = Lock(ItemPredicate(tests = setOf(ComponentTest.PotionTest(PotionGroup.Listed(listOf(Potion.of("swiftness")))))))

        fun test(translator: ItemTranslator) = (translator.tagOf(lock) as Nbt.Compound).values["predicates"]

        test(old) shouldBe record("minecraft:potion_contents" to texts("minecraft:swiftness"))
        test(new) shouldBe record("minecraft:potion_contents" to record("potions" to texts("minecraft:swiftness")))
    }

    test("the sides of a pot were only item keys before 26.3, with a brick for nothing") {
        val pot = PotDecorations(back = bread, left = null, right = stone, front = null)
        old.tagOf(pot) shouldBe texts("minecraft:bread", "minecraft:brick", "minecraft:stone", "minecraft:brick")
        old.read("pot_decorations", texts("minecraft:brick", "minecraft:stone")) shouldBe
            stone.with(PotDecorations(back = null, left = stone, right = null, front = null))
        (new.tagOf(pot) as Nbt.Compound).values.keys shouldBe setOf("back", "right")

        old.refusal(pot.copy(left = stone.withAmount(2))) shouldBe
            ItemMismatch(
                listOf("minecraft:pot_decorations", "left"),
                "Before Minecraft 26.3 a side keeps only the type of its item.",
            )
    }

    test("components in a predicate have the form of their release too") {
        val lock = Lock(ItemPredicate(components = setOf(Enchantments(mapOf(Enchantment.of("mending") to 1)))))
        val levels = record("minecraft:mending" to Nbt.IntValue(1))

        fun components(translator: ItemTranslator) = (translator.tagOf(lock) as Nbt.Compound).values["components"]

        components(old) shouldBe record("minecraft:enchantments" to record("levels" to levels))
        components(new) shouldBe record("minecraft:enchantments" to levels)
    }

    test("an entity goes back only to the release it was saved on") {
        val tag = record("id" to Nbt.Text("minecraft:bee"), "Health" to Nbt.FloatValue(4f))
        val copied = new.read("entity_data", tag)
        val bee = SpawnedEntity(SavedEntity(EntityType.of("bee"), record("Health" to Nbt.FloatValue(4f)), GameVersion(26, 3)))

        copied shouldBe stone.with(bee)
        new.tagOf(bee) shouldBe tag
        old.refusal(bee) shouldBe
            ItemMismatch(
                listOf("minecraft:entity_data"),
                "Its data was saved in Minecraft 26.3, and Minecraft 1.21.4 may read it differently.",
            )
    }

    test("an effect keeps a strength above 127 in one byte, and never ends at -1") {
        val speed = StatusEffect(PotionEffectType.of("speed"), amplifier = 200, duration = null)
        val saved = (new.tagOf(PotionContents(effects = listOf(speed))) as Nbt.Compound).values.getValue("custom_effects")
        val fields = (saved.elements().single() as Nbt.Compound).values

        fields["amplifier"] shouldBe Nbt.ByteValue(-56)
        fields["duration"] shouldBe Nbt.IntValue(-1)
    }

    test("what the game leaves out of an effect is read as the game means it") {
        val effect = record("id" to Nbt.Text("minecraft:speed"), "show_particles" to Nbt.ByteValue(0))
        new.read("potion_contents", record("custom_effects" to list(effect))) shouldBe
            stone.with(
                PotionContents(effects = listOf(StatusEffect(PotionEffectType.of("speed"), showParticles = false, showIcon = false))),
            )
    }

    test("the account of a head and the place of a lodestone are numbers in a row") {
        val head = HeadProfile(account = AccountId("069a79f4-44e9-4726-a5be-fca90e38aaf5"))
        (new.tagOf(head) as Nbt.Compound).values["id"] shouldBe
            Nbt.Ints(listOf(0x069a79f4, 0x44e94726, 0xa5befca9.toInt(), 0x0e38aaf5))

        val dock = LodestoneTracker(BlockLocation(World.of("the_nether"), -12, 64, 7))
        (new.tagOf(dock) as Nbt.Compound).values["target"] shouldBe
            record("dimension" to Nbt.Text("minecraft:the_nether"), "pos" to Nbt.Ints(listOf(-12, 64, 7)))
    }

    test("what the game writes in a short form is read as the whole") {
        val predicate = record("nbt" to Nbt.Text("{Lock:\"ferry\"}"))
        new.read("can_break", predicate) shouldBe
            stone.with(CanBreak(listOf(BlockPredicate(data = record("Lock" to Nbt.Text("ferry"))))))
        new.read("writable_book_content", record("pages" to list(Nbt.Text("Day one")))) shouldBe
            stone.with(BookContent(listOf(BookPage("Day one"))))
        new.read("lock", record("count" to Nbt.IntValue(3))) shouldBe stone.with(Lock(ItemPredicate(count = WholeRange(3, 3))))
        new.read("consumable", record("sound" to Nbt.Text("ferry:horn"))) shouldBe
            stone.with(Consumable(sound = ItemSound.Named(SoundEvent("ferry:horn"))))
        new.read("consumable", record("consume_seconds" to Nbt.FloatValue(2f))) shouldBe stone.with(Consumable(time = 2.seconds))
    }

    test("a kind the game may add later is refused by name") {
        val effect = record("type" to Nbt.Text("minecraft:explode"))
        shouldThrow<Unfaithful> { new.read("consumable", record("on_consume_effects" to list(effect))) }.problems shouldBe
            listOf(
                ItemMismatch(
                    listOf("minecraft:consumable", "on_consume_effects", "0"),
                    "Typewriter cannot keep the kind `minecraft:explode`.",
                ),
            )
    }
}
