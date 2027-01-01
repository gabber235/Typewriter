package com.typewritermc.realm.storage

import com.typewritermc.types.listValue
import com.typewritermc.types.mapValue
import com.typewritermc.types.named
import com.typewritermc.types.record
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
import skirout.editor.v1.type_catalog.TypeUse
import kotlin.random.Random

private const val SEED = 20_270_101

private fun type(name: String) =
    NamedTypeUse(
        definition = TypeDefinitionId(typeId = TypeId.DeclaredWrapper(DeclaredTypeId(value = name)), revision = 1),
        arguments = emptyList(),
    )

private fun Random.value(depth: Int): DataValue = if (depth == 0 || nextInt(13) < 8) plain() else holding(depth - 1)

private fun Random.plain(): DataValue =
    listOf(
        DataValue.NULL,
        DataValue.UNIT,
        DataValue.UNFILLED,
        DataValue.BooleanWrapper(nextBoolean()),
        DataValue.IntegerWrapper(nextInt(20).toString()),
        DataValue.FloatWrapper(nextInt(20).toDouble()),
        DataValue.StringValueWrapper(listOf("", "a", "native:0", "[13,0]").random(this)),
        DataValue.TypeUseWrapper(TypeUse.NamedWrapper(type("held"))),
    ).random(this)

/** A value with others in it, which go [depth] deeper at most. */
private fun Random.holding(depth: Int): DataValue =
    when (nextInt(5)) {
        0 -> DataValue.listValue(items(depth))
        1 -> DataValue.setValue(items(depth))
        2 -> DataValue.mapValue(List(nextInt(4)) { MapRow(id = id(it), key = value(0), value = value(depth)) })
        3 -> DataValue.record(List(nextInt(4)) { "field$it" to value(depth) }.toMap())
        else -> DataValue.named(type("type${nextInt(4)}"), value(depth))
    }

private fun Random.items(depth: Int) = List(nextInt(4)) { ListItem(id = id(it), value = value(depth)) }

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

        val stored =
            DataValue.serializer
                .toJson(blocks)
                .packed()
                .toString()

        Regex("01a2ad91").findAll(stored).count() shouldBe 1
        Regex("native:").findAll(stored).count() shouldBe 0
        Regex("lucky").findAll(stored).count() shouldBe 1
    }
}
