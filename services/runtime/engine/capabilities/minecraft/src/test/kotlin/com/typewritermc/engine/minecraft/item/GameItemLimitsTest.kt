package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.item.ItemFormulas.with
import com.typewritermc.engine.minecraft.key.EntityType
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.engine.minecraft.key.TrimPattern
import com.typewritermc.engine.minecraft.text.RichText
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.microseconds
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/** What the generated components refuse, and what they say about releases and the items inside them. */
val GameItemLimitsTest by testSuite {
    val old = GameVersion(1, 21, 4)
    val new = GameVersion(26, 3)
    val stone = MinecraftItem(ItemType.of("stone"))
    val weapon = Weapon(itemDamagePerAttack = 1, disableBlockingFor = 5.seconds)

    fun reasons(
        component: ItemComponent,
        version: GameVersion,
    ) = stone.with(component).mismatches(version).map { it.reason }

    test("a value the game would refuse is refused with a reason") {
        val anyMob = EntityTypeGroup.Listed(emptyList())
        val star = FireworkBurst(FireworkShape.Star)
        val damage = ComponentTest.DamageTest(taken = WholeRange(min = 1))
        val refused =
            listOf<Pair<String, () -> Any>>(
                "The visibility must be at most 10.0, not 11.0." to { MobVisibility(anyMob, 11f) },
                "The visibility must be finite." to { MobVisibility(anyMob, Float.NaN) },
                "The diameter must be more than 0.0, not 0.0." to { ConsumeEffect.TeleportRandomly(diameter = 0f) },
                "The amplifier must be at most 255, not 256." to { StatusEffect(PotionEffectType.of("speed"), amplifier = 256) },
                "The text can be at most 32 characters long, not 33." to { BookTitle("x".repeat(33)) },
                "There must be 4 lines, not 1." to { SignFront(listOf(RichText("one"))) },
                "There can be 0 to 256 bursts, not 257." to { Fireworks(List(257) { star }) },
                "The time must be a number of whole milliseconds, not 1us." to { Consumable(time = 1.microseconds) },
                "The time must not be below zero." to { Consumable(time = (-1).seconds) },
                "The duration must be a number of whole ticks of 50 milliseconds, not 75ms." to
                    { AttackAnimation(duration = 75.milliseconds) },
                "A range cannot go from 3 down to 1." to { WholeRange(3, 1) },
                "Each component can be tested once." to { ItemPredicate(tests = setOf(damage, ComponentTest.DamageTest())) },
                "`minecraft:damage` has a test of its own." to { ComponentTest.Present(DamageTaken.type) },
                "`ferry` is not the id of an account, such as `069a79f4-44e9-4726-a5be-fca90e38aaf5`." to { AccountId("ferry") },
            )
        for ((reason, create) in refused) {
            withClue(reason) { shouldThrow<IllegalArgumentException> { create() }.message shouldBe reason }
        }
    }

    test("a part only some releases have is named there, and asked for where the game needs it") {
        val material = TrimMaterialChoice.Own(assetName = "brass", description = RichText("Brass"))
        val trim = ArmorTrim(material, TrimPatternChoice.Named(TrimPattern.of("coast")))

        reasons(trim, new) shouldBe listOf("Minecraft 26.3 no longer has the asset name.", "Minecraft 26.3 needs the palette.")
        reasons(trim, old) shouldBe listOf("Minecraft 1.21.4 needs the ingredient.")
        reasons(trim, GameVersion(1, 21, 5)).shouldBeEmpty()
        reasons(Consumable(animation = UseAnimation.Spear), old) shouldBe listOf("The spear needs Minecraft 1.21.11 or newer.")
    }

    test("a component a predicate compares with has to exist on the server too") {
        val lock = Lock(ItemPredicate(components = setOf(weapon)))
        reasons(lock, old) shouldBe listOf("`minecraft:weapon`: It needs Minecraft 1.21.5 or newer.")
        reasons(lock, new).shouldBeEmpty()
    }

    test("the saved data of an entity fits only its own release, unless there is none") {
        fun bee(data: Nbt.Compound) = SpawnedEntity(SavedEntity(EntityType.of("bee"), data, new))
        val health = Nbt.Compound(mapOf("Health" to Nbt.FloatValue(4f)))

        reasons(bee(health), new).shouldBeEmpty()
        reasons(bee(health), old) shouldBe
            listOf("Its data was saved in Minecraft 26.3, and Minecraft 1.21.4 may read it differently.")
        reasons(bee(Nbt.Compound(emptyMap())), old).shouldBeEmpty()
    }

    test("an item deep inside a predicate is found by its place") {
        val holding = ItemPredicate(components = setOf(UseRemainder(stone.with(weapon))))
        val container = ComponentTest.ContainerTest(ItemsPredicate(contains = listOf(holding)))
        val places =
            mapOf(
                holding to "key.components.minecraft:use_remainder.item",
                ItemPredicate(tests = setOf(container)) to
                    "key.tests.ContainerTest.items.contains.0.components.minecraft:use_remainder.item",
            )
        for ((predicate, place) in places) {
            stone.with(Lock(predicate)).mismatches(old) shouldBe
                listOf(ItemMismatch(listOf("minecraft:lock", place, "minecraft:weapon"), "It needs Minecraft 1.21.5 or newer."))
        }
    }

    test("every item inside a component can be replaced, and nothing else changes with it") {
        val bowl = MinecraftItem(ItemType.of("bowl"))
        val samples = ItemComponentSamples(stone, new)
        for (component in samples.each + samples.otherForms) {
            withClue(component) {
                component.mapHeld { _, item -> item } shouldBe component
                val replaced = component.mapHeld { _, _ -> bowl }
                replaced.held() shouldBe component.held().mapValues { bowl }
                replaced.mapHeld { _, _ -> stone } shouldBe component
            }
        }
    }

    test("two places in one component never have the same name") {
        val holding = ItemPredicate(components = setOf(UseRemainder(stone)))
        val counted = ItemsPredicateCount(holding, WholeRange(min = 1))
        val items = ItemsPredicate(contains = listOf(holding, holding), count = listOf(counted))
        val tests = setOf(ComponentTest.ContainerTest(items), ComponentTest.BundleTest(items))
        val blocks = BlockPredicate(components = setOf(UseRemainder(stone)), tests = tests)
        val replaced = mutableListOf<String>()

        CanBreak(listOf(blocks, blocks)).mapHeld { place, item -> item.also { replaced += place } }

        replaced.size shouldBe 14
        replaced.distinct() shouldBe replaced
    }
}
