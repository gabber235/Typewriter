package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.item.InventoryFormulas.countOf
import com.typewritermc.engine.minecraft.item.InventoryFormulas.isAlike
import com.typewritermc.engine.minecraft.item.ItemFormulas.customData
import com.typewritermc.engine.minecraft.item.ItemFormulas.text
import com.typewritermc.engine.minecraft.item.ItemFormulas.with
import com.typewritermc.engine.minecraft.item.ItemFormulas.without
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.text.RichText
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe

/** What a ticket plugin would offer. */
private data class TicketItem(
    val ticket: String,
    val level: Int,
    override val amount: Int = 1,
) : Item {
    override fun withAmount(amount: Int): TicketItem = copy(amount = amount)
}

val InventoryTest by testSuite {
    val paper = MinecraftItem(ItemType.of("paper"))
    val breakSound = ComponentType.of("break_sound")
    val ticket = paper.with(CustomData(Nbt.Compound(mapOf("ticket" to Nbt.Text("ferry")))))

    fun carrying(vararg items: FoundItem) = Inventory(items.mapIndexed { index, item -> FilledSlot(InventorySlot.Storage(index), item) })

    test("a count adds up the genuine items of every stack, renamed ones included and lookalikes left out") {
        val inventory =
            carrying(
                FoundItem(ticket.withAmount(3)),
                FoundItem(paper.with(CustomName(RichText("Ferry ticket"))).withAmount(20)),
                FoundItem(ticket.with(CustomName(RichText("Mine"))).withAmount(2)),
            )

        inventory.countOf { it.stack.customData?.text("ticket") == "ferry" } shouldBe 5
    }

    test("an item is recognised by the form of its plugin as well as by its exact stack") {
        val found = FoundItem(ticket.withAmount(4), TicketItem("ferry", level = 2, amount = 4))

        found.isAlike(TicketItem("ferry", level = 2)) shouldBe true
        found.isAlike(TicketItem("ferry", level = 3)) shouldBe false
        found.isAlike(ticket) shouldBe true
        found.isAlike(paper) shouldBe false
    }

    test("a ticket its plugin recognises stays the same ticket once renamed, and a counterfeit with its looks does not count") {
        val looks = CustomName(RichText("Ferry ticket"))
        val renamed = FoundItem(ticket.with(CustomName(RichText("Mine"))), TicketItem("ferry", level = 2))
        val counterfeit = FoundItem(paper.with(looks))
        val ferry = TicketItem("ferry", level = 2)

        carrying(renamed, counterfeit).countOf { it.isAlike(ferry) } shouldBe 1
        counterfeit.isAlike(ticket.with(looks)) shouldBe false
    }

    test("an item written out with its defaults is like the stack a server makes of it") {
        val defaults = ItemDefaults(setOf(MaxStackSize(64), Rarity(RarityTier.Common)), unread = setOf(breakSound))
        val written = paper.copy(components = ItemComponents.Exact(setOf(MaxStackSize(64), Rarity(RarityTier.Common), Glider)))
        // A server keeps only what differs from the defaults: here one more component, and one default the item leaves out.
        val made = paper.with(Glider).without(breakSound)

        FoundItem(made, defaults = defaults).isAlike(written.withAmount(9)) shouldBe true
        FoundItem(paper.with(Glider), defaults = defaults).isAlike(written) shouldBe false
        FoundItem(made.without(Rarity.type), defaults = defaults).isAlike(written) shouldBe false
        FoundItem(made.with(MaxStackSize(1)), defaults = defaults).isAlike(written) shouldBe false
    }

    test("a change that restates a default changes nothing about what an item is like") {
        val defaults = ItemDefaults(setOf(MaxStackSize(64)))

        FoundItem(paper, defaults = defaults).isAlike(paper.with(MaxStackSize(64)).without(Glider.Address.type)) shouldBe true
        FoundItem(paper, defaults = defaults).isAlike(paper.without(MaxStackSize.type)) shouldBe false
        FoundItem(paper, defaults = defaults).isAlike(MinecraftItem(ItemType.of("stone"))) shouldBe false
    }

    // One server on which a chest holds paper, and a stew leaves a bowl.
    val sized = ItemDefaults(setOf(MaxStackSize(64)), unread = setOf(breakSound))
    val bowl = MinecraftItem(ItemType.of("bowl"))
    val stew = MinecraftItem(ItemType.of("mushroom_stew"))
    val chest = MinecraftItem(ItemType.of("chest"))
    val server =
        mapOf(
            paper.type to sized,
            bowl.type to sized,
            chest.type to sized,
            stew.type to ItemDefaults(setOf(MaxStackSize(1), UseRemainder(bowl))),
        )

    fun found(stack: MinecraftItem) = FoundItem(stack, null, server.getValue(stack.type), stack.heldDefaults { server.getValue(it) })

    fun exactly(vararg components: ItemComponent) = ItemComponents.Exact(setOf(*components))

    test("an item inside another can write its defaults out too, in every component that holds items") {
        val made = paper.with(Glider).without(breakSound).withAmount(3)
        val written = made.copy(components = exactly(MaxStackSize(64), Glider))

        for (holding in listOf<(Item) -> ItemComponent>(
            { Container(mapOf(4 to it)) },
            { BundleContents(listOf(it)) },
            { ChargedProjectiles(listOf(it)) },
            { UseRemainder(it) },
            { PotDecorations(left = it) },
            { SulfurCubeContent(it) },
            { Lock(ItemPredicate(components = setOf(UseRemainder(it)))) },
        )) {
            val stack = found(chest.with(holding(made)))
            withClue(stack.stack) {
                stack.isAlike(chest.with(holding(written))) shouldBe true
                stack.isAlike(chest.with(holding(written.withAmount(2)))) shouldBe false
                stack.isAlike(chest.with(holding(paper.with(Glider).withAmount(3)))) shouldBe false
            }
        }
    }

    test("where an item lies inside another matters") {
        val stack = found(chest.with(Container(mapOf(0 to paper, 1 to bowl))))

        stack.isAlike(chest.with(Container(mapOf(1 to paper, 0 to bowl)))) shouldBe false
        found(chest.with(BundleContents(listOf(paper, bowl)))).isAlike(chest.with(BundleContents(listOf(bowl, paper)))) shouldBe false
        found(chest.with(PotDecorations(back = paper))).isAlike(chest.with(PotDecorations(front = paper))) shouldBe false
    }

    test("defaults are written out at any depth") {
        fun nested(ticket: Item) = chest.with(Container(mapOf(0 to chest.with(BundleContents(listOf(ticket))))))
        val written = paper.copy(components = exactly(MaxStackSize(64)))

        found(nested(paper.without(breakSound))).isAlike(nested(written)) shouldBe true
        found(nested(paper)).isAlike(nested(written)) shouldBe false
    }

    test("an item a type holds by default can be written out as well") {
        val writtenBowl = bowl.with(MaxStackSize(64))

        found(stew).isAlike(stew.copy(components = exactly(MaxStackSize(1), UseRemainder(writtenBowl)))) shouldBe true
        found(stew).isAlike(stew.copy(components = exactly(MaxStackSize(1), UseRemainder(writtenBowl.withAmount(2))))) shouldBe false
        found(stew).isAlike(stew.without(UseRemainder.type)) shouldBe false
    }

    test("without the defaults of what it holds, a written out item inside does not pass for one that inherits") {
        val stack = FoundItem(chest.with(Container(mapOf(0 to paper))), defaults = sized)

        stack.isAlike(chest.with(Container(mapOf(0 to paper)))) shouldBe true
        stack.isAlike(chest.with(Container(mapOf(0 to paper.copy(components = exactly()))))) shouldBe false
    }

    test("a name or lore written another way is the same when it looks the same, also on an item inside") {
        val made = paper.with(CustomName(RichText("<red>Ferry"))).with(Lore(listOf(RichText("<gold><bold>One way"))))
        val written =
            paper
                .with(CustomName(RichText("<color:#FF5555>Fer</color><red>ry</red>")))
                .with(Lore(listOf(RichText("<b><gold>One</gold><gold> way"))))

        found(made).isAlike(written) shouldBe true
        found(chest.with(BundleContents(listOf(made)))).isAlike(chest.with(BundleContents(listOf(written)))) shouldBe true
        found(made).isAlike(written.with(CustomName(RichText("<blue>Ferry")))) shouldBe false
    }

    test("a slot outside the inventory is refused") {
        shouldThrow<IllegalArgumentException> { InventorySlot.Storage(36) }
        shouldThrow<IllegalArgumentException> { InventorySlot.Storage(-1) }
    }
}
