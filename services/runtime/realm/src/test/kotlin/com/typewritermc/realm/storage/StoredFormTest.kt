package com.typewritermc.realm.storage

import com.typewritermc.types.named
import com.typewritermc.types.record
import com.typewritermc.types.listValue
import com.typewritermc.types.mapValue
import com.typewritermc.types.setValue
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.DeclaredTypeId
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeId
import kotlin.random.Random

private const val SEED = 20_270_101

private fun type(name: String) =
    NamedTypeUse(
        definition = TypeDefinitionId(typeId = TypeId.DeclaredWrapper(DeclaredTypeId(value = name)), revision = 1),
        arguments = emptyList(),
    )

private fun Random.value(depth: Int): DataValue =
    when (nextInt(if (depth == 0) 8 else 13)) {
        0 -> DataValue.NULL
        1 -> DataValue.UNIT
        2 -> DataValue.UNFILLED
        3 -> DataValue.BooleanWrapper(nextBoolean())
        4 -> DataValue.IntegerWrapper(nextInt(20).toString())
        5 -> DataValue.FloatWrapper(nextInt(20).toDouble())
        6 -> DataValue.StringValueWrapper(listOf("", "a", "native:0", "[13,0]").random(this))
        7 -> DataValue.TypeUseWrapper(skirout.editor.v1.type_catalog.TypeUse.NamedWrapper(type("held")))
        8 -> DataValue.listValue(items(depth))
        9 -> DataValue.setValue(items(depth))
        10 -> DataValue.mapValue(List(nextInt(4)) { MapRow(id = id(it), key = value(0), value = value(depth - 1)) })
        11 -> DataValue.record(List(nextInt(4)) { "field$it" to value(depth - 1) }.toMap())
        else -> DataValue.named(type("type${nextInt(4)}"), value(depth - 1))
    }

private fun Random.items(depth: Int) = List(nextInt(4)) { ListItem(id = id(it), value = value(depth - 1)) }

/** An ID of one of the kinds there are: made from its own position, from another one, by an author, or none. */
private fun Random.id(position: Int) = ItemId(value = listOf("native:$position", "native:${nextInt(4)}", "authored", "").random(this))

val StoredFormTest by testSuite {
    test("whatever a value holds, its stored form reads back as the same value") {
        val random = Random(SEED)
        repeat(2_000) {
            val value = DataValue.serializer.toJson(random.value(depth = 4))
            withClue(value) { Json.parseToJsonElement(value.packed().toString()).unpacked() shouldBe value }
        }
    }

    test("a type is said once however often it occurs, and an ID only when an author gave it") {
        val block = type("01a2ad91d7347cc7828b19c43fb13b33")
        val blocks =
            DataValue.setValue(
                List(100) {
                    ListItem(
                        id = ItemId(value = if (it == 7) "lucky" else "native:$it"),
                        value = DataValue.named(block, DataValue.StringValueWrapper("block $it")),
                    )
                },
            )

        val stored = DataValue.serializer.toJson(blocks).packed().toString()

        Regex("01a2ad91").findAll(stored).count() shouldBe 1
        Regex("native:").findAll(stored).count() shouldBe 0
        Regex("lucky").findAll(stored).count() shouldBe 1
    }
}
