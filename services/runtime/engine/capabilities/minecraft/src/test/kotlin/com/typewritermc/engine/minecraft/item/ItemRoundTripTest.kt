package com.typewritermc.engine.minecraft.item

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.complete
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.GameRule
import com.typewritermc.engine.minecraft.key.ItemTag
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.server.EnchantmentFacts
import com.typewritermc.engine.minecraft.server.GameRuleFacts
import com.typewritermc.engine.minecraft.server.GameRuleValue
import com.typewritermc.engine.minecraft.server.ItemReport
import com.typewritermc.engine.minecraft.server.ItemReportDefinition
import com.typewritermc.engine.minecraft.server.RegistryReport
import com.typewritermc.engine.minecraft.server.RegistryReportDefinition
import com.typewritermc.engine.minecraft.server.TagContents
import com.typewritermc.engine.minecraft.server.reportedBy
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.testkit.generatedProviders
import com.typewritermc.testkit.generatedTypeCatalog
import com.typewritermc.testkit.ready
import com.typewritermc.types.FactoryNativeBindingRegistry
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.fieldMap
import com.typewritermc.types.named
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse

val ItemRoundTripTest by testSuite {
    val saved = SavedItems()
    val stone = MinecraftItem(ItemType.of("stone"))
    val samples = ItemComponentSamples(stone, GameVersion(26, 3))

    test("a renamed item with a removed default and plugin data comes back as it was saved") {
        val ticket =
            MinecraftItem(
                type = ItemType.of("paper"),
                amount = 3,
                components =
                    ItemComponents.Inherited(
                        overrides = setOf(CustomName(RichText("<gold>Ferry")), CustomData(everyTag())),
                        removed = setOf(MaxStackSize.type, ComponentType.of("someplugin:unknown")),
                    ),
            )
        saved.reopen(ticket) shouldBe ticket
    }

    test("an exact component set stays exact") {
        val exact = stone.copy(components = ItemComponents.Exact(setOf(MaxStackSize(64))))
        saved.reopen(exact) shouldBe exact
        val empty = stone.copy(components = ItemComponents.Exact())
        saved.reopen(empty) shouldBe empty
    }

    test("every component comes back as it was saved, in every form it can have") {
        (samples.each + samples.otherForms).forEach { component ->
            withClue(component) {
                val item = stone.copy(components = ItemComponents.Inherited(setOf(component)))
                saved.reopen(item) shouldBe item
            }
        }
    }

    test("the round trip covers every component this module declares") {
        samples.each.map { it::class.qualifiedName } shouldContainExactlyInAnyOrder saved.componentClasses()
    }

    test("Minecraft's own item is the only form until a plugin adds one") {
        saved.forms() shouldBe listOf(MinecraftItemDefinition.id)
    }

    test("the deepest item and the deepest data this module accepts can still be saved together") {
        val data = (1 until MAX_NBT_DEPTH).fold(Nbt.Compound(emptyMap())) { inner, _ -> Nbt.Compound(mapOf("in" to inner)) }
        val innermost = stone.copy(components = ItemComponents.Inherited(setOf(CustomData(data))))
        val deepest =
            (1 until MAX_ITEM_NESTING).fold(innermost) { inner, _ ->
                stone.copy(components = ItemComponents.Inherited(setOf(Container(mapOf(0 to inner)))))
            }
        saved.reopen(deepest) shouldBe deepest
    }

    test("a report about items comes back as it was saved") {
        val report =
            mapOf(
                ItemType.of("stone") to ItemDefaults(setOf(MaxStackSize(64)), setOf(ComponentType.of("break_sound"))),
                ItemType.of("bread") to ItemDefaults(setOf(MaxStackSize(64), Food(5, 6f, false)), emptySet()),
                ItemType.of("sword") to ItemDefaults(setOf(MaxStackSize(1)), setOf(ComponentType.of("break_sound"))),
            ).reportedBy(Engine(EngineId("survival")))

        saved.reopen(report) shouldBe report
    }

    test("a report about registries keeps apart what is empty and what the server cannot tell") {
        val report =
            RegistryReport(
                Engine(EngineId("survival")),
                keys = mapOf("biome" to setOf("minecraft:plains"), "recipe" to emptySet()),
                itemTags = mapOf(ItemTag.of("logs") to TagContents(setOf(ItemTag.of("oak_logs")), setOf(ItemType.of("birch_log")))),
                blockTags = emptyMap(),
                entityTypeTags = null,
                enchantments = mapOf(Enchantment.of("sharpness") to EnchantmentFacts(1, 5)),
                gameRules = mapOf(GameRule.of("keep_inventory") to GameRuleFacts(GameRuleValue.TrueOrFalse)),
            )

        saved.reopen(report) shouldBe report
    }

    test("a saved item with a component both set and removed does not open") {
        val valid = ItemComponents.Inherited(removed = setOf(Food.type))
        val food = ItemComponents.Inherited(overrides = setOf(Food(1, 1f, true)))
        shouldThrow<IllegalArgumentException> { saved.reopenMerged(valid, food) }.message shouldBe
            "An item cannot both set and remove these components: minecraft:food."
    }
}

private fun everyTag() =
    Nbt.Compound(
        mapOf(
            "byte" to Nbt.ByteValue(Byte.MIN_VALUE),
            "short" to Nbt.ShortValue(Short.MAX_VALUE),
            "int" to Nbt.IntValue(Int.MIN_VALUE),
            "long" to Nbt.LongValue(Long.MAX_VALUE),
            "float" to Nbt.FloatValue(0.1f),
            "double" to Nbt.DoubleValue(0.1),
            "text" to Nbt.Text("ferry €"),
            "bytes" to Nbt.Bytes(listOf(1, -1)),
            "ints" to Nbt.Ints(listOf(1, 1)),
            "longs" to Nbt.Longs(emptyList()),
            "items" to Nbt.Items(listOf(Nbt.Compound(mapOf("in" to Nbt.Items(emptyList()))), Nbt.IntValue(1))),
        ),
    )

/** The saved form of items under this module's generated types. */
private class SavedItems {
    private val catalog = generatedTypeCatalog("items")
    private val bindings =
        FactoryNativeBindingRegistry(
            catalog,
            generatedProviders<NativeBindingFactory>(GeneratedProviderKind.NativeBinding).distinctBy { it.provider },
        )
    private val item = ready(ItemDefinition.id.use())

    fun reopen(value: Item): Any? = open(item, encode(item, value))

    fun reopen(value: ItemReport): Any? = ready(ItemReportDefinition.id.use()).let { open(it, encode(it, value)) }

    fun reopen(value: RegistryReport): Any? = ready(RegistryReportDefinition.id.use()).let { open(it, encode(it, value)) }

    /** Opens the saved form of [first] with the overrides of [second], which no Kotlin value can hold. */
    fun reopenMerged(
        first: ItemComponents.Inherited,
        second: ItemComponents.Inherited,
    ): Any? {
        val type = ready(ItemComponentsDefinition.id.use())
        val merged = encode(type, first).fields() + ("overrides" to encode(type, second).fields().getValue("overrides"))
        return open(type, DataValue.named((encode(type, first) as DataValue.NamedWrapper).actualType, DataValue.record(merged)))
    }

    fun forms() = catalog.concreteForms(item).map { (it.use as TypeUse.NamedWrapper).value.definition }

    fun componentClasses(): List<String?> =
        catalog.concreteForms(ready(ItemComponentDefinition.id.use())).map { bindings.bind(it).nativeClass?.qualifiedName }

    private fun ready(use: TypeUse) = catalog.ready(use)

    private fun encode(
        type: CheckedType,
        value: Any,
    ): DataValue {
        @Suppress("UNCHECKED_CAST")
        return (bindings.bind(type) as NativeBinding<Any>).encode(value)
    }

    private fun open(
        type: CheckedType,
        saved: DataValue,
    ): Any? = bindings.bind(type).decode((type.complete(saved) as CompletenessResult.Complete).value)

    private fun DataValue.fields() = ((this as DataValue.NamedWrapper).payload as DataValue.RecordWrapper).value.fieldMap
}
