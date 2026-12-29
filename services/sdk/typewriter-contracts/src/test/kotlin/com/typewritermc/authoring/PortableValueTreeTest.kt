package com.typewritermc.authoring

import com.typewritermc.types.listValue
import com.typewritermc.types.mapValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.qualified
import com.typewritermc.types.record
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValuePath

val PortableValueTreeTest by testSuite {
    test("unset restores following after an equal write") {
        val style = TypeDefinitionId.qualified("test", "style").namedUse()
        val authored = DataValue.named(style, DataValue.record(mapOf("title" to DataValue.NULL)))
        val path = ValuePath.root.field("lines")
        val current = DataValue.IntegerWrapper("4")
        val pinned = (authored.writeField(path, current) as ValueReplacement.Replaced).value

        pinned.locate(path) shouldBe LocatedPortableValue.Value(current)
        pinned.unsetField(path) shouldBe ValueReplacement.Replaced(authored)
        authored.unsetField(path) shouldBe ValueReplacement.Replaced(authored)
        authored.unsetField(ValuePath.root) shouldBe ValueReplacement.Unavailable(ValuePath.root)
    }

    test("unset preserves collection identity and only clears the selected field") {
        val row = ItemId(value = "row")
        val sibling = DataValue.StringValueWrapper("")
        val record = DataValue.record(mapOf("title" to DataValue.UNFILLED, "sound" to sibling))
        val root = DataValue.listValue(listOf(ListItem(id = row, value = record)))
        val item = ValuePath(segments = listOf(PathSegment.createItem(id = row)))
        root.unsetField(item) shouldBe ValueReplacement.Unavailable(item)
        root.unsetField(item.field("title")) shouldBe
            ValueReplacement.Replaced(
                DataValue.listValue(listOf(ListItem(id = row, value = DataValue.record(mapOf("sound" to sibling))))),
            )
    }

    test("removing takes out a whole item, map row or field, and every other keeps its place") {
        val (first, second) = listOf("first", "second").map { ItemId(value = it) }
        val value = DataValue.StringValueWrapper("value")

        fun at(id: ItemId) = ValuePath(segments = listOf(PathSegment.createItem(id = id)))

        fun list(vararg ids: ItemId) = DataValue.listValue(ids.map { ListItem(id = it, value = value) })

        fun map(vararg ids: ItemId) =
            DataValue.mapValue(ids.map { MapRow(id = it, key = DataValue.StringValueWrapper(it.value), value = value) })
        list(first, second).remove(at(first)) shouldBe ValueReplacement.Replaced(list(second))
        map(first, second).remove(at(first)) shouldBe ValueReplacement.Replaced(map(second))
        DataValue.record(mapOf("a" to value, "b" to value)).remove(ValuePath.root.field("a")) shouldBe
            ValueReplacement.Replaced(DataValue.record(mapOf("b" to value)))
        value.remove(at(first)) shouldBe ValueReplacement.Unavailable(at(first))
    }

    test("map rows remain distinct locations and expose structural observations") {
        val row = ItemId(value = "row")
        val path =
            ValuePath(
                segments =
                    listOf(
                        PathSegment.createField(name = "mapping"),
                        PathSegment.createItem(id = row),
                        PathSegment.MAP_VALUE,
                    ),
            )
        val value =
            DataValue.record(
                mapOf(
                    "mapping" to
                        DataValue.named(
                            TypeDefinitionId.qualified("test", "mapping").namedUse(),
                            DataValue.mapValue(
                                listOf(
                                    MapRow(
                                        id = row,
                                        key = DataValue.StringValueWrapper("key"),
                                        value = DataValue.StringValueWrapper("value"),
                                    ),
                                ),
                            ),
                        ),
                ),
            )
        val steps = mutableListOf<StructuralStep>()

        value.locate(path, steps::add) shouldBe LocatedPortableValue.Value(DataValue.StringValueWrapper("value"))
        steps shouldContainExactly
            listOf(
                StructuralStep.Form(ValuePath.root),
                StructuralStep.Form(ValuePath.root.field("mapping")),
                StructuralStep.Membership(ValuePath.root.field("mapping")),
                StructuralStep.Form(
                    ValuePath(
                        segments =
                            listOf(
                                PathSegment.createField(name = "mapping"),
                                PathSegment.createItem(id = row),
                            ),
                    ),
                ),
            )
    }

    test("field writing distinguishes terminal insertion from a missing parent") {
        val root = DataValue.record(emptyMap())
        val terminal = ValuePath.root.field("created")
        val nested = ValuePath(segments = listOf(PathSegment.createField(name = "missing"), PathSegment.createField(name = "child")))

        root.replace(terminal, DataValue.StringValueWrapper("value")) shouldBe ValueReplacement.Unavailable(terminal)
        root.writeField(terminal, DataValue.StringValueWrapper("value")) shouldBe
            ValueReplacement.Replaced(
                DataValue.record(mapOf("created" to DataValue.StringValueWrapper("value"))),
            )
        root.writeField(nested, DataValue.StringValueWrapper("value")) shouldBe ValueReplacement.Unavailable(nested)
    }

    test("descendants preserve named wrappers and map branch paths") {
        val row = ItemId(value = "row")
        val field = ValuePath.root.field("wrapped")
        val value =
            DataValue.record(
                mapOf(
                    "wrapped" to
                        DataValue.named(
                            TypeDefinitionId.qualified("test", "wrapped").namedUse(listOf(ScalarKind.TEXT.use)),
                            DataValue.mapValue(
                                listOf(
                                    MapRow(
                                        id = row,
                                        key = DataValue.StringValueWrapper("key"),
                                        value =
                                            DataValue.listValue(
                                                listOf(
                                                    ListItem(id = ItemId(value = "value"), value = DataValue.StringValueWrapper("nested")),
                                                ),
                                            ),
                                    ),
                                ),
                            ),
                        ),
                ),
            )

        value.descendants().map(LocatedValueNode::path).toList() shouldContainExactly
            listOf(
                ValuePath.root,
                field,
                field,
                ValuePath(
                    segments = listOf(PathSegment.createField(name = "wrapped"), PathSegment.createItem(id = row), PathSegment.MAP_KEY),
                ),
                ValuePath(
                    segments = listOf(PathSegment.createField(name = "wrapped"), PathSegment.createItem(id = row), PathSegment.MAP_VALUE),
                ),
                ValuePath(
                    segments =
                        listOf(
                            PathSegment.createField(name = "wrapped"),
                            PathSegment.createItem(id = row),
                            PathSegment.MAP_VALUE,
                            PathSegment.createItem(id = ItemId(value = "value")),
                        ),
                ),
            )
    }
}
