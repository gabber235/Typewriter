package com.typewritermc.formula

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.DefaultInitializationRuntime
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.authoring.PlacementDefinition
import com.typewritermc.authoring.complete
import com.typewritermc.testkit.ready
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.integer
import com.typewritermc.types.listValue
import com.typewritermc.types.mapValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.nullable
import com.typewritermc.types.record
import com.typewritermc.types.setValue
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.catalog.InputAnswer
import skirout.editor.v1.catalog.PreparationOperation
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PrepareValueResult
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.TypeUse

/**
 * Where a formula may give a part of a plain Var's value. The panel admits the same values, so each case here is one its
 * own validation has to answer alike.
 */
val ComputedPartsTest by testSuite {
    val placement = GraphPlacementDefinition.id.use()
    val plainInts = listOf(DataValue.integer(1), DataValue.integer(2))

    test("a field, an item, a set element and both sides of a map row may each hold a formula") {
        plain(placement, placed(computed(int))).verdict(placement) shouldBe COMPLETE
        plain(listUse(int), list(int, computed(int), DataValue.integer(2))).verdict(listUse(int)) shouldBe COMPLETE
        plain(listUse(placement), list(placement, placed(computed(int)))).verdict(listUse(placement)) shouldBe COMPLETE
        plain(listUse(placement), list(placement, computed(placement))).verdict(listUse(placement)) shouldBe COMPLETE
        plain(setUse(int), set(int, computed(int), DataValue.integer(2))).verdict(setUse(int)) shouldBe COMPLETE
        plain(mapUse(int, int), map(computed(int), DataValue.integer(2))).verdict(mapUse(int, int)) shouldBe COMPLETE
        plain(mapUse(int, int), map(DataValue.integer(1), computed(int))).verdict(mapUse(int, int)) shouldBe COMPLETE
    }

    test("a Var starts as a plain value, unfinished only where its value is") {
        fun start(type: TypeUse) =
            DefaultInitializationRuntime(formulaCatalog, formulaBindings).stepNow(
                PreparationOperation.StartWrapper(
                    ValuePreparationRequest(
                        catalog = formulaCatalog.generation,
                        target = PreparationTarget.ValueWrapper(type),
                        suppliedValue = null,
                    ),
                ),
            )

        start(varOf(int, CHAIN)).shouldBeInstanceOf<PrepareValueResult.ReadyWrapper>().value.content shouldBe
            PreparedContent.ValueWrapper(plain(int, DataValue.integer(0)))
        val union = PlacementDefinition.id.use()
        val asked = start(varOf(union, CHAIN)).shouldBeInstanceOf<PrepareValueResult.NeedsInputWrapper>().value
        asked.content shouldBe PreparedContent.ValueWrapper(plain(union, DataValue.UNFILLED))
        asked.requiredInputs.map { it.expected } shouldBe listOf(union)
    }

    test("a field of the case a union value holds may hold a formula") {
        val union = PlacementDefinition.id.use()
        plain(union, placed(computed(int))).verdict(union) shouldBe COMPLETE
    }

    test("a nullable part takes a formula of its nullable type, apart from null and from unfinished") {
        val items = listUse(int.nullable())
        plain(items, list(int.nullable(), computed(int.nullable()))).verdict(items) shouldBe COMPLETE
        plain(items, list(int.nullable(), DataValue.NULL)).verdict(items) shouldBe COMPLETE
        plain(items, list(int.nullable(), DataValue.UNFILLED)).verdict(items) shouldBe UNFINISHED
        plain(items, list(int.nullable(), computed(int.nullable(), DataValue.UNFILLED))).verdict(items) shouldBe UNFINISHED
    }

    test("a part refuses a formula that reads another context or gives another type") {
        val other = listOf("level" to int)
        plain(placement, placed(computed(int, context = other))).verdict(placement) shouldBe "unreadable_actual_type"
        plain(placement, placed(computed(placement))).verdict(placement) shouldBe "unreadable_actual_type"
    }

    test("a part refuses a formula that is not stored as one") {
        plain(placement, placed(computed(int, DataValue.integer(1)))).verdict(placement) shouldBe "expected_named"
        plain(placement, placed(DataValue.named(varComputed(int, CHAIN), DataValue.integer(1)))).verdict(placement) shouldBe
            "expected_record"
    }

    test("outside a Var no part takes a formula") {
        placed(computed(int, context = emptyList())).verdictAs(placement) shouldBe "wrong_scalar"
        list(int, computed(int)).verdictAs(listUse(int)) shouldBe "wrong_scalar"
    }

    test("the whole plain value takes no formula, since the Var around it already has one") {
        plain(placement, computed(placement)).verdict(placement) shouldBe "unreadable_actual_type"
        plain(int, computed(int)).verdict(int) shouldBe "wrong_scalar"
    }

    test("a Var declared inside the value reads its own context and gives it to its own parts") {
        val inner = listOf("level" to int)
        val items = listUse(varOf(placement, inner))

        fun held(value: DataValue) = plain(items, list(varOf(placement, inner), value)).verdict(items)

        held(computed(placement, context = inner)) shouldBe COMPLETE
        held(computed(placement, context = CHAIN)) shouldBe "unreadable_actual_type"
        held(plain(placement, placed(computed(int, context = inner)), inner)) shouldBe COMPLETE
        held(plain(placement, placed(computed(int, context = CHAIN)), inner)) shouldBe "unreadable_actual_type"
    }

    test("a function inside the value keeps its body and takes no formula around it") {
        val score = function("level" to int, result = int)
        val items = listUse(score)
        plain(items, list(score, formulaValue("level * chain"))).verdict(items) shouldBe COMPLETE
        plain(items, list(score, computed(score))).verdict(items) shouldBe "unreadable_actual_type"
    }

    test("a value with computed parts crosses into Kotlin as a mixed Var, whichever type it is read as, and back as it is stored") {
        val use = varOf(placement, CHAIN)
        val stored = plain(placement, placed(computed(int)))
        val crossed = decode<Var<GraphPlacement, Any>>(use, stored)

        encode(use, crossed) shouldBe stored
        crossed shouldBe decode<Var<GraphPlacement, Any>>(use, stored)
        crossed.shouldBeInstanceOf<Var.Mixed<GraphPlacement, Any>>()
        decode<Any>((stored as DataValue.NamedWrapper).value.actualType.use, stored) shouldBe crossed

        val ints = listUse(int)
        decode<Var<List<Int>, Any>>(varOf(ints, CHAIN), plain(ints, list(int, *plainInts.toTypedArray()))) shouldBe Var.Value(listOf(1, 2))
    }

    test("preparing a value asks only for its unfinished parts and keeps the formulas beside them") {
        val ints = listUse(int)
        val runtime = DefaultInitializationRuntime(formulaCatalog, formulaBindings)
        val request =
            ValuePreparationRequest(
                catalog = formulaCatalog.generation,
                target = PreparationTarget.ValueWrapper(varOf(ints, CHAIN)),
                suppliedValue = plain(ints, list(int, computed(int), DataValue.UNFILLED)),
            )

        val asked = runtime.stepNow(PreparationOperation.StartWrapper(request)).shouldBeInstanceOf<PrepareValueResult.NeedsInputWrapper>()
        val input = asked.value.requiredInputs.single()
        input.expected shouldBe int
        val answers = listOf(InputAnswer(path = input.path, value = DataValue.integer(2)))
        val ready =
            runtime
                .stepNow(PreparationOperation.createResume(draft = asked.value, answers = answers))
                .shouldBeInstanceOf<PrepareValueResult.ReadyWrapper>()

        ready.value.content shouldBe PreparedContent.ValueWrapper(plain(ints, list(int, computed(int), DataValue.integer(2))))
    }
}

private const val COMPLETE = "complete"
private const val UNFINISHED = "unfinished"

/** What the formulas of the Vars here read. */
private val CHAIN: List<Pair<String, TypeUse>> = listOf("chain" to int)

private fun plain(
    type: TypeUse,
    value: DataValue,
    context: List<Pair<String, TypeUse>> = CHAIN,
): DataValue = DataValue.named(varValue(type, context), DataValue.record("value" to value))

/** A formula in the place of a [type]. */
private fun computed(
    type: TypeUse,
    formula: DataValue = formulaValue("1"),
    context: List<Pair<String, TypeUse>> = CHAIN,
): DataValue = DataValue.named(varComputed(type, context), DataValue.record("formula" to formula))

private fun placed(x: DataValue): DataValue =
    DataValue.named(
        GraphPlacementDefinition.id.namedUse(),
        DataValue.record("x" to x, "y" to DataValue.integer(0), "width" to DataValue.integer(1), "height" to DataValue.integer(1)),
    )

private fun setUse(item: TypeUse): TypeUse = StandardTypes.set.use(listOf(item))

private fun mapUse(
    key: TypeUse,
    value: TypeUse,
): TypeUse = StandardTypes.map.use(listOf(key, value))

private fun items(values: Array<out DataValue>) =
    values.mapIndexed { index, value -> ListItem(id = ItemId(value = "item$index"), value = value) }

private fun list(
    item: TypeUse,
    vararg values: DataValue,
): DataValue = DataValue.named(StandardTypes.list.namedUse(listOf(item)), DataValue.listValue(items(values)))

private fun set(
    item: TypeUse,
    vararg values: DataValue,
): DataValue = DataValue.named(StandardTypes.set.namedUse(listOf(item)), DataValue.setValue(items(values)))

private fun map(
    key: DataValue,
    value: DataValue,
): DataValue =
    DataValue.named(
        StandardTypes.map.namedUse(listOf(int, int)),
        DataValue.mapValue(listOf(MapRow(id = ItemId(value = "row"), key = key, value = value))),
    )

/** What admission says of this value where a Var of [held] is declared: that it fits, or the first problem's code. */
private fun DataValue.verdict(held: TypeUse): String = verdictAs(varOf(held, CHAIN))

private fun DataValue.verdictAs(use: TypeUse): String =
    when (val result = formulaCatalog.ready(use).complete(this)) {
        is CompletenessResult.Complete -> COMPLETE
        is CompletenessResult.Unfinished -> UNFINISHED
        is CompletenessResult.Invalid -> result.problems.first().code
    }
