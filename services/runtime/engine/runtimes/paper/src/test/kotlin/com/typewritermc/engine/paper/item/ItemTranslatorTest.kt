package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.BundleContents
import com.typewritermc.engine.minecraft.item.ComponentAddress
import com.typewritermc.engine.minecraft.item.DamageTaken
import com.typewritermc.engine.minecraft.item.DyedColor
import com.typewritermc.engine.minecraft.item.Enchantments
import com.typewritermc.engine.minecraft.item.Food
import com.typewritermc.engine.minecraft.item.Glider
import com.typewritermc.engine.minecraft.item.ItemComponent
import com.typewritermc.engine.minecraft.item.ItemComponentSamples
import com.typewritermc.engine.minecraft.item.ItemComponents
import com.typewritermc.engine.minecraft.item.ItemFormulas.with
import com.typewritermc.engine.minecraft.item.ItemFormulas.without
import com.typewritermc.engine.minecraft.item.ItemMismatch
import com.typewritermc.engine.minecraft.item.ItemName
import com.typewritermc.engine.minecraft.item.JukeboxPlayable
import com.typewritermc.engine.minecraft.item.MaxStackSize
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.item.TooltipDisplay
import com.typewritermc.engine.minecraft.item.Unbreakable
import com.typewritermc.engine.minecraft.item.UseCooldown
import com.typewritermc.engine.minecraft.item.UseRemainder
import com.typewritermc.engine.minecraft.item.Weapon
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.key.JukeboxSong
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.types.Color
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

private val stone = MinecraftItem(ItemType.of("stone"))
private val bread = MinecraftItem(ItemType.of("bread"))
private val chest = MinecraftItem(ItemType.of("chest"))
private val sharp = mapOf(Enchantment.of("sharpness") to 5)

private val hides = "show_in_tooltip" to Nbt.ByteValue(0)

private fun List<ItemComponent>.withAll(): MinecraftItem = fold(stone) { item, component -> item.with(component) }

private fun refusals(translate: () -> Unit): List<ItemMismatch> = shouldThrow<Unfaithful>(translate).problems

val ItemTranslatorTest by testSuite {
    val old = ItemTranslator(OLD_SERVER)
    val new = ItemTranslator(NEW_SERVER)

    test("every component comes back from the tags of each release that has it") {
        // These samples also set a part that only a later release has.
        val tooNew = setOf("attribute_modifiers", "consumable", "equippable", "profile", "tool").map { "minecraft:$it" }
        for ((server, refused) in listOf(OLD_SERVER to tooNew, NEW_SERVER to emptyList<String>())) {
            val each = ItemComponentSamples(stone, server.version).each
            each.map { it.address().type }.toSet() shouldBe MINECRAFT_COMPONENTS.map { it.address.type }.toSet()
            val offered = each.filter { server.version in it.address().availability }
            val kept = offered.filter { it.address().type.key !in refused }.withAll()

            withClue(server.version) {
                offered
                    .withAll()
                    .mismatches(server.version)
                    .map { it.path.first() }
                    .toSet() shouldBe refused.toSet()
                ItemTranslator(server).let { it.read(it.tags(kept)) } shouldBe kept
            }
        }
    }

    test("every other form of a component comes back from the tags of each release that can keep it") {
        for (form in ItemComponentSamples(stone, NEW_SERVER.version).otherForms) {
            val item = stone.with(form)
            val able = listOf(OLD_SERVER, MIDDLE_SERVER, NEW_SERVER).filter { item.mismatches(it.version).isEmpty() }
            withClue(form) {
                able.shouldNotBeEmpty()
                able.forEach { server -> ItemTranslator(server).let { it.read(it.tags(item)) } shouldBe item }
            }
        }
    }

    test("components have the fields each release saves them with") {
        val item =
            stone
                .with(Enchantments(sharp))
                .with(DyedColor(Color.parseRgb("#FF0000")))
                .with(JukeboxPlayable(JukeboxSong.of("cat")))
                .with(ItemName(RichText("<lang:ferry.ticket>")))
        val levels = record("minecraft:sharpness" to Nbt.IntValue(5))

        new.components(item) shouldBe
            mapOf(
                "minecraft:enchantments" to levels,
                "minecraft:dyed_color" to Nbt.IntValue(0xFF0000),
                "minecraft:jukebox_playable" to Nbt.Text("minecraft:cat"),
                "minecraft:item_name" to record("translate" to Nbt.Text("ferry.ticket")),
            )
        old.components(item) shouldBe
            mapOf(
                "minecraft:enchantments" to record("levels" to levels),
                "minecraft:dyed_color" to record("rgb" to Nbt.IntValue(0xFF0000)),
                "minecraft:jukebox_playable" to record("song" to Nbt.Text("minecraft:cat")),
                "minecraft:item_name" to Nbt.Text("{\"translate\":\"ferry.ticket\"}"),
            )
    }

    test("a written out disc keeps its native song unless the song or its visibility changed") {
        val cat = JukeboxPlayable(JukeboxSong.of("cat"))
        val disc = MinecraftItem(ItemType.of("music_disc_cat"), components = ItemComponents.Exact(setOf(cat)))
        val server =
            ServerItems(OLD_SERVER.version, OLD_SERVER.dataVersion, OLD_SERVER.components, { cat }) { setOf(JukeboxPlayable.type) }
        val translator = ItemTranslator(server)
        val song = "minecraft:jukebox_playable"

        translator.components(disc) shouldBe emptyMap()
        val changed = disc.with(JukeboxPlayable(JukeboxSong.of("ward")))
        translator.components(changed)[song] shouldBe record("song" to Nbt.Text("minecraft:ward"))
        translator.components(disc.with(TooltipDisplay(false, setOf(JukeboxPlayable.type))))[song] shouldBe
            record("song" to Nbt.Text("minecraft:cat"), hides)
        translator.components(disc.copy(components = ItemComponents.Inherited(setOf(cat))))[song] shouldBe
            record("song" to Nbt.Text("minecraft:cat"))
    }

    test("hidden tooltip lines move between the switches of 1.21.4 and the tooltip display of later releases") {
        val levels = record("minecraft:sharpness" to Nbt.IntValue(5))
        val saved =
            stack(
                "stone",
                "enchantments" to record("levels" to levels, hides),
                "unbreakable" to record(hides),
                "hide_tooltip" to record(),
                "hide_additional_tooltip" to record(),
            )
        val item =
            stone.with(Enchantments(sharp)).with(Unbreakable).with(
                TooltipDisplay(true, TooltipDisplay.ADDITIONAL + Enchantments.type + Unbreakable.Address.type),
            )

        old.read(saved) shouldBe item
        old.tags(item) shouldBe saved
        new.read(new.tags(item)) shouldBe item
    }

    test("lines an older server cannot hide are refused instead of shown") {
        val display = TooltipDisplay(hideTooltip = false, hidden = setOf(Enchantments.type))
        refusals { old.tags(stone.with(display)) }.map { it.path } shouldBe listOf(listOf("minecraft:tooltip_display"))
    }

    test("the server's own item stays apart from what a stack removes and what it sets") {
        val saved = stack("bread", "!food" to record(), "max_stack_size" to Nbt.IntValue(1))
        val item = bread.without(Food.type).with(MaxStackSize(1))

        new.read(saved) shouldBe item
        new.tags(item) shouldBe saved
    }

    test("an exact item takes away every default it does not name") {
        val item = bread.copy(components = ItemComponents.Exact(setOf(MaxStackSize(1))))
        new.tags(item) shouldBe stack("bread", "max_stack_size" to Nbt.IntValue(1), "!rarity" to record(), "!food" to record())
    }

    test("removing a component the server is too old for asks nothing of it, and any other unknown one is refused") {
        old.components(stone.without(Weapon.type)) shouldBe emptyMap()
        refusals { old.tags(stone.without(ComponentType.of("added_later"))) } shouldBe
            listOf(ItemMismatch(listOf("minecraft:added_later"), "This server has no such component."))
    }

    test("a stack with data Typewriter has no place for is refused, and every such place is named") {
        val held = stack("stone", "added_later" to Nbt.IntValue(1))
        val inside = record("slot" to Nbt.IntValue(4), "item" to held)
        val saved =
            stack(
                "chest",
                "added_later" to Nbt.IntValue(1),
                "container" to list(inside),
                "tooltip_display" to record("split_lines" to Nbt.ByteValue(0)),
                "trim" to record("material" to record(), "pattern" to Nbt.Text("minecraft:coast")),
                "food" to record("nutrition" to Nbt.IntValue(-1), "saturation" to Nbt.FloatValue(1f)),
            )
        refusals { new.read(saved) } shouldBe
            listOf(
                ItemMismatch(listOf("minecraft:added_later"), "Typewriter cannot keep this component yet."),
                ItemMismatch(listOf("minecraft:container", "4", "minecraft:added_later"), "Typewriter cannot keep this component yet."),
                ItemMismatch(listOf("minecraft:tooltip_display"), "Typewriter cannot keep `split_lines`."),
                ItemMismatch(listOf("minecraft:trim", "material"), "The field `description` is missing."),
                ItemMismatch(listOf("minecraft:food"), "Food cannot give -1 nutrition."),
            )
    }

    test("a held item without changes can be only its key") {
        val saved = stack("stone", "use_remainder" to Nbt.Text("minecraft:bread"))
        new.read(saved) shouldBe stone.with(UseRemainder(bread))
    }

    test("a time keeps the short number it was written with, and one that would change is refused") {
        fun cooldown(seconds: Float) = stack("stone", "use_cooldown" to record("seconds" to Nbt.FloatValue(seconds)))

        new.read(cooldown(0.1f)) shouldBe stone.with(UseCooldown(100.milliseconds, null))
        refusals { new.read(cooldown(1e-12f)) }.map { it.path } shouldBe listOf(listOf("minecraft:use_cooldown", "seconds"))
    }

    test("a colour with more than red, green and blue is refused") {
        refusals { new.read(stack("stone", "dyed_color" to Nbt.IntValue(-1))) } shouldBe
            listOf(ItemMismatch(listOf("minecraft:dyed_color"), "This colour holds more than red, green and blue."))
    }

    test("an extension's component is read and written by its own adapter") {
        val translator = ItemTranslator(NEW_SERVER, MINECRAFT_COMPONENTS + ADDED_LATER)
        val saved = stack("stone", "added_later" to Nbt.IntValue(3))
        val item = stone.with(AddedLater(3))

        translator.read(saved) shouldBe item
        translator.tags(item) shouldBe saved
        val twice = MINECRAFT_COMPONENTS + ADDED_LATER + ADDED_LATER
        shouldThrow<IllegalArgumentException> { ItemTranslator(NEW_SERVER, twice) }.message shouldBe
            "The component `minecraft:added_later` has 2 adapters, but it can have only one."
    }

    test("what the server kept passes only when it says the same") {
        fun problems(
            asked: MinecraftItem,
            kept: Nbt.Compound,
        ): List<ItemMismatch> =
            try {
                new.requireKept(new.tags(asked), kept, new::tags)
                emptyList()
            } catch (refusal: Unfaithful) {
                refusal.problems
            }

        // The game leaves out a change that is the default already, and from 26.1 on the count of a single held item.
        problems(bread.with(MaxStackSize(64)).without(Glider.Address.type), stack("bread")).shouldBeEmpty()
        val held = record("id" to Nbt.Text("minecraft:bread"))
        problems(chest.with(BundleContents(listOf(bread))), stack("chest", "bundle_contents" to list(held))).shouldBeEmpty()

        problems(stone.with(DamageTaken(3)), stack("stone")) shouldBe
            listOf(ItemMismatch(listOf("minecraft:damage"), "The server did not keep this."))
        problems(bread.without(Food.type), stack("bread")) shouldBe
            listOf(ItemMismatch(listOf("minecraft:food"), "The server did not keep this."))
        problems(stone.with(DamageTaken(3)), stack("stone", "damage" to Nbt.IntValue(2))) shouldBe
            listOf(ItemMismatch(listOf("minecraft:damage"), "The server changed this."))
        problems(stone, stack("stone", "damage" to Nbt.IntValue(2))) shouldBe
            listOf(ItemMismatch(listOf("minecraft:damage"), "The server added this."))
    }
}

/** A component of the game the Minecraft capability does not have, as an extension would add it. */
private data class AddedLater(
    val number: Int,
) : ItemComponent {
    override fun address() = Companion

    companion object : ComponentAddress<AddedLater>("added_later", AddedLater::class.java)
}

private val ADDED_LATER =
    ComponentAdapter(AddedLater, read = { AddedLater(it.wholeNumber()) }, write = { Nbt.IntValue(it.number) })
