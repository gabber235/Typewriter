package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.BlockPredicate
import com.typewritermc.engine.minecraft.item.BundleContents
import com.typewritermc.engine.minecraft.item.CanBreak
import com.typewritermc.engine.minecraft.item.ChargedProjectiles
import com.typewritermc.engine.minecraft.item.Container
import com.typewritermc.engine.minecraft.item.CustomName
import com.typewritermc.engine.minecraft.item.Food
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemComponent
import com.typewritermc.engine.minecraft.item.ItemComponents
import com.typewritermc.engine.minecraft.item.ItemDefaults
import com.typewritermc.engine.minecraft.item.ItemFormulas.with
import com.typewritermc.engine.minecraft.item.ItemFormulas.without
import com.typewritermc.engine.minecraft.item.ItemMismatch
import com.typewritermc.engine.minecraft.item.ItemPredicate
import com.typewritermc.engine.minecraft.item.Lock
import com.typewritermc.engine.minecraft.item.MAX_ITEM_NESTING
import com.typewritermc.engine.minecraft.item.MaxStackSize
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.PotDecorations
import com.typewritermc.engine.minecraft.item.Rarity
import com.typewritermc.engine.minecraft.item.RarityTier
import com.typewritermc.engine.minecraft.item.SulfurCubeContent
import com.typewritermc.engine.minecraft.item.UseRemainder
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.text.RichText
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe

/** A copy that holds the defaults of its server too. */
val WrittenOutTest by testSuite {
    val food = Food(nutrition = 5, saturation = 6f, canAlwaysEat = false)
    val named = CustomName(RichText("Ferry snack"))
    val sound = ComponentType.of("break_sound")
    val defaults = ItemDefaults(setOf(MaxStackSize(64), Rarity(RarityTier.Common), food), unread = setOf(sound))

    fun bread(
        removed: Set<ComponentType> = emptySet(),
        amount: Int = 3,
    ) = MinecraftItem(
        ItemType.of("bread"),
        amount,
        ItemComponents.Inherited(overrides = setOf(named, MaxStackSize(16)), removed = removed),
    )

    test("it holds each default the item keeps, its own values in place of others, and nothing it took away") {
        val written = bread(setOf(sound, food.address().type)).writtenOut { defaults }

        written shouldBe bread().copy(components = ItemComponents.Exact(setOf(named, MaxStackSize(16), Rarity(RarityTier.Common))))
    }

    test("a default Typewriter cannot read refuses the copy, unless the item replaces or removes it") {
        shouldThrow<Unfaithful> { bread().writtenOut { defaults } }.problems shouldBe
            listOf(ItemMismatch(listOf("minecraft:break_sound"), "Typewriter cannot read this default of the item."))
    }

    // A server where a chest and paper have a size, a stew leaves a bowl, and nobody can read the sound of a bell.
    val sized = MaxStackSize(64)
    val stewSize = MaxStackSize(1)
    val chest = MinecraftItem(ItemType.of("chest"))
    val paper = MinecraftItem(ItemType.of("paper"))
    val bowl = MinecraftItem(ItemType.of("bowl"))
    val stew = MinecraftItem(ItemType.of("mushroom_stew"))
    val bell = MinecraftItem(ItemType.of("bell"))
    val server =
        mapOf(
            chest.type to ItemDefaults(setOf(sized)),
            paper.type to ItemDefaults(setOf(sized)),
            bowl.type to ItemDefaults(setOf(sized)),
            stew.type to ItemDefaults(setOf(stewSize, UseRemainder(bowl))),
            bell.type to ItemDefaults(setOf(sized), unread = setOf(sound)),
        )

    fun MinecraftItem.exactly(vararg components: ItemComponent) = copy(components = ItemComponents.Exact(setOf(*components)))

    fun written(item: MinecraftItem) = item.writtenOut { server.getValue(it) }

    fun problems(item: MinecraftItem) = shouldThrow<Unfaithful> { written(item) }.problems

    test("an item inside another holds its defaults too, in every component that holds items") {
        val ticket = paper.with(named).withAmount(2)
        val exact = ticket.exactly(sized, named)

        for (holding in listOf<(Item) -> ItemComponent>(
            { Container(mapOf(4 to it)) },
            { BundleContents(listOf(it, it)) },
            { ChargedProjectiles(listOf(it)) },
            { UseRemainder(it) },
            { PotDecorations(left = it, front = it) },
            { SulfurCubeContent(it) },
            { Lock(ItemPredicate(components = setOf(UseRemainder(it)))) },
            { CanBreak(listOf(BlockPredicate(components = setOf(Container(mapOf(0 to it)))))) },
        )) {
            withClue(holding(ticket)) {
                written(chest.with(holding(ticket))) shouldBe chest.exactly(sized, holding(exact))
            }
        }
    }

    test("defaults are written out at every depth, also those of an item a type holds by default") {
        val stored = chest.with(Container(mapOf(0 to chest.with(BundleContents(listOf(stew, paper.without(MaxStackSize.type)))))))
        val exactStew = stew.exactly(stewSize, UseRemainder(bowl.exactly(sized)))

        written(stored) shouldBe
            chest.exactly(
                sized,
                Container(mapOf(0 to chest.exactly(sized, BundleContents(listOf(exactStew, paper.exactly()))))),
            )
    }

    test("a copy that is written out already stays as it is") {
        val exact = written(chest.with(Container(mapOf(0 to stew))))
        written(exact) shouldBe exact
    }

    test("every default inside that Typewriter cannot read is named by its place") {
        val inner = chest.with(BundleContents(listOf(paper, bell)))
        val lock = Lock(ItemPredicate(components = setOf(UseRemainder(bell))))
        val stored = bell.with(Container(mapOf(3 to inner, 7 to bell.without(sound)))).with(lock)

        problems(stored).map { it.path } shouldContainExactlyInAnyOrder
            listOf(
                listOf("minecraft:break_sound"),
                listOf("minecraft:container", "3", "minecraft:bundle_contents", "1", "minecraft:break_sound"),
                listOf("minecraft:lock", "key.components.minecraft:use_remainder.item", "minecraft:break_sound"),
            )
        problems(stored).map { it.reason }.distinct() shouldBe listOf("Typewriter cannot read this default of the item.")
    }

    test("defaults that nest an item deeper than one can be are refused where that happens") {
        fun nested(
            levels: Int,
            innermost: MinecraftItem,
        ) = (1 until levels).fold(innermost) { inner, _ -> chest.with(UseRemainder(inner)) }

        written(nested(MAX_ITEM_NESTING - 1, stew)).mismatches(NEW_SERVER.version) shouldBe emptyList()
        problems(nested(MAX_ITEM_NESTING, stew)) shouldBe
            listOf(
                ItemMismatch(
                    List(MAX_ITEM_NESTING) { listOf("minecraft:use_remainder", "item") }.flatten(),
                    "Items can hold items at most $MAX_ITEM_NESTING deep.",
                ),
            )
    }

    test("a type that holds itself by default is refused instead of written out forever") {
        val once = ItemDefaults(setOf(UseRemainder(chest)))
        shouldThrow<Unfaithful> { chest.writtenOut { once } }
            .problems
            .single()
            .reason shouldBe "Items can hold items at most $MAX_ITEM_NESTING deep."

        val full = ItemDefaults(setOf(Container((0..255).associateWith { chest })))
        shouldThrow<Unfaithful> { chest.writtenOut { full } }.problems shouldBe
            listOf(ItemMismatch(emptyList(), "Written out with its defaults, this item holds more than $MAX_WRITTEN_OUT parts."))
    }
}
