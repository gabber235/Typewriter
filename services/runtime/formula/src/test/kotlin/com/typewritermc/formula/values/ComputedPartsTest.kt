package com.typewritermc.formula.values

import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.mapKey
import com.typewritermc.authoring.of
import com.typewritermc.formula.Formula
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.Var
import com.typewritermc.formula.VarDefinition
import com.typewritermc.formula.eval.Evaluation
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.testing.Chained
import com.typewritermc.formula.testing.ChainedDefinition
import com.typewritermc.formula.testing.Haul
import com.typewritermc.formula.testing.HaulDefinition
import com.typewritermc.formula.testing.JudgedDefinition
import com.typewritermc.formula.testing.LootDefinition
import com.typewritermc.formula.testing.RecordSource
import com.typewritermc.formula.testing.Reward
import com.typewritermc.formula.testing.RewardDefinition
import com.typewritermc.formula.testing.RewardStyle
import com.typewritermc.formula.testing.RewardStyleDefinition
import com.typewritermc.formula.testing.execution
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.judgingUse
import com.typewritermc.formula.testing.read
import com.typewritermc.formula.testing.sourceRecord
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.field
import com.typewritermc.types.functionUse
import com.typewritermc.types.integer
import com.typewritermc.types.listValue
import com.typewritermc.types.mapValue
import com.typewritermc.types.member
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.setValue
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.MapRow
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** Formulas that give parts of a plain Var's value: found, evaluated in the Var's one context, and put into its place. */
val ComputedPartsTest by testSuite {
    val at = ValueLocation.of(LOOT).field("loot")
    val haul = at.field("value")

    test("a record is assembled from its plain parts and the ones formulas give, all in one context") {
        val source =
            loot(
                gold = formula("chain + 1"),
                rewards = listOf("a" to reward(DataValue.integer(3)), "b" to reward(formula("chain * 2"))),
                tags = listOf("a" to DataValue.integer(1), "b" to formula("chain")),
                odds = listOf(Triple("a", formula("chain"), formula("chain + 5"))),
            )

        source.execution().read(at, mapOf("chain" to 4)) shouldBe
            Haul(gold = 5, rewards = listOf(Reward(3, false), Reward(8, false)), tags = setOf(1, 4), odds = mapOf(4 to 9))
    }

    test("a part is read alone, and only its own formula needs its context") {
        val values = loot(gold = formula("chain + 1"), rewards = listOf("a" to reward(DataValue.integer(3)))).execution()

        values.read(haul.field("gold"), mapOf("chain" to 4)) shouldBe 5
        values.read(haul.field("rewards")) shouldBe listOf(Reward(3, false))
        shouldThrow<IllegalStateException> { values.read(at) }.message shouldContain "chain"
    }

    test("what a run read of a part is kept with its context, so it can be read again") {
        val values = loot(gold = formula("chain + 1")).execution()
        val observed = values.observe(at, mapOf("chain" to 4))

        observed.evidence.inputs.keys shouldBe setOf("chain")
        checkNotNull(values.replay(observed.evidence)).value shouldBe observed.value
    }

    test("a part that fails fails the whole at its own place, a formula that fails and one with a problem alike") {
        for (broken in listOf("chain / 0", "missing + 1")) {
            val values = loot(rewards = listOf("a" to reward(formula(broken)))).execution()
            val place = haul.field("rewards").item(ItemId(value = "a")).field("gold")

            shouldThrow<IllegalStateException> { values.read(at, mapOf("chain" to 4)) }.message shouldContain "Failed to read $place"
        }
    }

    test("a formula gives a set element or map key that is there already, and the value fails at that formula") {
        val element = loot(tags = listOf("a" to DataValue.integer(4), "b" to formula("chain"))).execution()
        val key =
            loot(
                odds = listOf(Triple("a", formula("chain"), DataValue.integer(1)), Triple("b", DataValue.integer(4), DataValue.integer(2))),
            ).execution()

        element.read(at, mapOf("chain" to 5)) shouldBe Haul(1, emptyList(), setOf(4, 5), emptyMap())
        shouldThrow<IllegalStateException> { element.read(at, mapOf("chain" to 4)) }.message shouldContain
            "${FormulaFailure.Duplicate(haul.field("tags").item(ItemId(value = "b")))}"
        shouldThrow<IllegalStateException> { key.read(at, mapOf("chain" to 4)) }.message shouldContain
            "${FormulaFailure.Duplicate(haul.field("odds").item(ItemId(value = "a")).mapKey())}"
    }

    test("a formula in a row stays with that row when the rows change order") {
        val first = "a" to reward(formula("chain"))
        val second = "b" to reward(DataValue.integer(9))
        val gold = haul.field("rewards").item(ItemId(value = "a")).field("gold")

        for (rows in listOf(listOf(first, second), listOf(second, first))) {
            val values = loot(rewards = rows).execution()
            values.read(gold, mapOf("chain" to 4)) shouldBe 4
            (values.read(haul.field("rewards"), mapOf("chain" to 4)) as List<*>) shouldBe
                rows.map { (id, _) -> Reward(if (id == "a") 4 else 9, false) }
        }
    }

    test("changing a plain sibling does not evaluate a computed part again") {
        val before = loot(gold = DataValue.integer(1), tags = listOf("a" to formula("2 + 2")))
        val after = loot(gold = DataValue.integer(2), tags = listOf("a" to formula("2 + 2")))
        val tag = Evaluate(haul.field("tags").item(ItemId(value = "a")))
        val graph = TrackedGraph<ValueSource>(before)
        graph.read(tag) shouldBe Evaluation.Value(4)
        graph.read(Evaluate(at))

        graph.advance(after, valueChanges(LOOT, before.records[LOOT], after.records.getValue(LOOT)).toSet())
        val work = GraphWork(listKeys = true)
        graph.pin(work).read(tag) shouldBe Evaluation.Value(4)
        graph.pin(work).read(Evaluate(at))

        work.recomputed() shouldNotContain tag
        work.recomputed() shouldContain Evaluate(at)
    }

    test("a place inside what a formula gives is read out of its value") {
        val part = loot(rewards = listOf("a" to computed(rewardUse, "Reward(gold = chain)"))).execution()
        val reward = haul.field("rewards").item(ItemId(value = "a"))

        part.read(reward.field("gold"), mapOf("chain" to 4)) shouldBe 4
        part.read(reward.field("chest"), mapOf("chain" to 4)) shouldBe false
        val observed = part.observe(reward.field("gold"), mapOf("chain" to 4))
        checkNotNull(part.replay(observed.evidence)) shouldBe observed

        val failing = loot(rewards = listOf("a" to computed(rewardUse, "Reward(gold = chain / 0)"))).execution()
        shouldThrow<IllegalStateException> { failing.read(reward.field("gold"), mapOf("chain" to 4)) }.message shouldContain
            "Failed to read $reward"
    }

    test("into a declared Var a place is read through its value, and not without it") {
        val style = ResourceId(value = "style")
        val computed = sourceRecord(RewardStyleDefinition.id.use(), RewardStyle(Var.Computed(Formula("Reward(gold = 4)"))))
        val source = RecordSource(mapOf(style to computed))
        val reward = ValueLocation.of(style).field("reward")

        source.execution().read(reward.field("value").field("gold")) shouldBe 4
        TrackedGraph<ValueSource>(source).read(FormulaAbove(reward.field("gold"))) shouldBe null
    }

    test("changing the formula of a sibling neither checks nor evaluates a computed part again") {
        val tags = listOf("a" to formula("2 + 2"))
        val before = loot(gold = formula("1 + 1"), tags = tags)
        val after = loot(gold = formula("1 + 2"), tags = tags)
        val tag = haul.field("tags").item(ItemId(value = "a"))
        val graph = TrackedGraph<ValueSource>(before)
        graph.read(Evaluate(tag)) shouldBe Evaluation.Value(4)

        graph.advance(after, valueChanges(LOOT, before.records[LOOT], after.records.getValue(LOOT)).toSet())
        val work = GraphWork(listKeys = true)
        graph.pin(work).read(Evaluate(tag)) shouldBe Evaluation.Value(4)

        work.recomputed() shouldNotContain Evaluate(tag)
        work.recomputed() shouldNotContain CheckFormula(tag.field("formula"))
    }

    test("a plain Var stored under an alias of a function reads as one stored under the function") {
        val judged = ResourceId(value = "judged")

        fun evaluated(held: TypeUse): Evaluation<Any?> {
            val value = DataValue.named(varCase("Value", held), DataValue.record("value" to formulaRecord("level * 2")))
            val record = AuthoringRecord.of(TypeSelection.of(JudgedDefinition.id), mapOf("judge" to value))
            return TrackedGraph<ValueSource>(RecordSource(mapOf(judged to record))).read(Evaluate(ValueLocation.of(judged).field("judge")))
        }

        val plain = evaluated(functionUse(parameters = listOf("level" to int), result = int))
        plain.shouldBeInstanceOf<Evaluation.Value<*>>()
        evaluated(judgingUse) shouldBe plain
    }

    test("a function body reads the context of the Var around it, and its own parameters first") {
        val judged = ResourceId(value = "judged")
        val judge = functionUse(parameters = listOf("level" to int), result = int)

        fun sites(body: String): List<FormulaSite> {
            val held = DataValue.named(varCase("Value", judge), DataValue.record("value" to formulaRecord(body)))
            val record = AuthoringRecord.of(TypeSelection.of(JudgedDefinition.id), mapOf("judge" to held))
            val graph = TrackedGraph<ValueSource>(RecordSource(mapOf(judged to record)))
            return graph.read(FormulasOf(judged)).also { sites ->
                checkNotNull(graph.read(CheckFormula(sites.single().at))).problems shouldBe emptyList()
            }
        }

        val site = sites("level + chain").single()
        site.expected.context.map { it.name } shouldBe listOf("chain")
        site.expected.parameters.map { it.name } shouldBe listOf("level")
    }
}

private val LOOT = ResourceId(value = "loot")

private val rewardUse: TypeUse = RewardDefinition.id.use()

/** The [case] of a Var of [value] whose formulas read the chain, as a `ChainContext` lowers. */
private fun varCase(
    case: String,
    value: TypeUse,
) = VarDefinition.id
    .member(case)
    .namedUse(listOf(value, functionUse(context = listOf("chain" to int), result = value)))

/** The formula [source] in the place of an Int of a plain value whose formulas read the chain. */
private fun formula(source: String): DataValue =
    checkNotNull(sourceRecord(ChainedDefinition.id.use(), Chained(Var.Computed(Formula(source)))).field("chained"))

/** The formula [source] in the place of a part of [type]. */
private fun computed(
    type: TypeUse,
    source: String,
): DataValue = DataValue.named(varCase("Computed", type), DataValue.record("formula" to formulaRecord(source)))

/** The stored body [source] alone. */
private fun formulaRecord(source: String): DataValue =
    checkNotNull(((formula(source) as DataValue.NamedWrapper).payload as DataValue.RecordWrapper).field("formula"))

private fun reward(gold: DataValue): DataValue =
    DataValue.named(RewardDefinition.id.namedUse(), DataValue.record("gold" to gold, "chest" to DataValue.BooleanWrapper(false)))

private fun items(items: List<Pair<String, DataValue>>) = items.map { (id, value) -> ListItem(id = ItemId(value = id), value = value) }

/** A source holding one Loot, a plain Var of a Haul of these parts. */
private fun loot(
    gold: DataValue = DataValue.integer(1),
    rewards: List<Pair<String, DataValue>> = emptyList(),
    tags: List<Pair<String, DataValue>> = emptyList(),
    odds: List<Triple<String, DataValue, DataValue>> = emptyList(),
): RecordSource {
    val haul =
        DataValue.named(
            HaulDefinition.id.namedUse(),
            DataValue.record(
                "gold" to gold,
                "rewards" to DataValue.named(StandardTypes.list.namedUse(listOf(rewardUse)), DataValue.listValue(items(rewards))),
                "tags" to DataValue.named(StandardTypes.set.namedUse(listOf(int)), DataValue.setValue(items(tags))),
                "odds" to
                    DataValue.named(
                        StandardTypes.map.namedUse(listOf(int, int)),
                        DataValue.mapValue(odds.map { (id, key, value) -> MapRow(id = ItemId(value = id), key = key, value = value) }),
                    ),
            ),
        )
    val held = DataValue.named(varCase("Value", HaulDefinition.id.use()), DataValue.record("value" to haul))
    return RecordSource(mapOf(LOOT to AuthoringRecord.of(TypeSelection.of(LootDefinition.id), mapOf("loot" to held))))
}
