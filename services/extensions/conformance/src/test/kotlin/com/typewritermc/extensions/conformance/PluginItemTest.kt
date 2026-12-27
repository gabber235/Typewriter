package com.typewritermc.extensions.conformance

import com.typewritermc.authoring.complete
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.engine.minecraft.item.Container
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.engine.minecraft.item.ItemComponents
import com.typewritermc.engine.minecraft.item.ItemDefinition
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.item.MinecraftItemDefinition
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.testkit.complete
import com.typewritermc.testkit.generatedProviders
import com.typewritermc.testkit.generatedTypeCatalog
import com.typewritermc.testkit.ready
import com.typewritermc.types.FactoryNativeBindingRegistry
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe

/** That a plugin only has to implement [Item] for entries to hold its items. */
val PluginItemTest by testSuite {
    val catalog = generatedTypeCatalog("plugin items")
    val factories = generatedProviders<NativeBindingFactory>(GeneratedProviderKind.NativeBinding).distinctBy { it.provider }
    val type = catalog.ready(ItemDefinition.id.use())

    @Suppress("UNCHECKED_CAST")
    val binding = FactoryNativeBindingRegistry(catalog, factories).bind(type) as NativeBinding<Item>

    fun reopen(item: Item): Item = binding.decode(type.complete(binding.encode(item)).complete())

    test("a creator chooses between Minecraft's own item and the plugin's") {
        catalog.concreteForms(type).map { it.use } shouldContainExactlyInAnyOrder
            listOf(MinecraftItemDefinition.id.use(), TicketItemDefinition.id.use())
    }

    test("a plugin's item keeps its own form, also inside a container") {
        val ticket = TicketItem("ferry", level = 2, amount = 5)
        reopen(ticket) shouldBe ticket

        val held = mapOf(0 to ticket, 26 to MinecraftItem(ItemType.of("stone")))
        val chest = MinecraftItem(ItemType.of("chest"), components = ItemComponents.Inherited(setOf(Container(held))))
        reopen(chest) shouldBe chest
    }
}
