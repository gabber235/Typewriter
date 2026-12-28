package com.typewritermc.engine.values

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.authoring.of
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.VariableDefinition
import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.stored.capture
import com.typewritermc.engine.stored.probe
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Formula
import com.typewritermc.formula.FormulaReference
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.ledger
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.EvaluatedWrite
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.RequirementDefinition
import com.typewritermc.stored.RequirementScope
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteContext
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.functionUse
import com.typewritermc.types.integerScalar
import com.typewritermc.types.nullable
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.IntegerWidth
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeSelection
import java.time.Instant
import kotlin.time.Duration

private val int = integerScalar(IntegerWidth.SIGNED_THIRTY_TWO).use

private fun rule(
    condition: String,
    message: Var<String, RequirementScope<Int>> = Var.Value(""),
    vararg names: String,
) = Requirement<Int>(Var.Computed(formula(condition, *names)), message)

private fun number(
    id: String,
    default: Int,
    vararg requirements: Requirement<Int>,
) = PublishedResource(
    id,
    VariableDefinition.id.use(listOf(ScalarKind.UNIT.use, int)),
    Variable<Unit, Int>(Ref(ResourceId("page")), GraphPlacement(), id, default = Var.Value(default), requirements = requirements.toList()),
    export = VariableFields.default.path,
)

/** What one write did as the engine predicts it, and whether it [waits] for the realm. */
private class Attempted(
    val waits: Boolean,
    result: EvaluatedWrite,
) {
    val refusal = result.refusal
    val changes =
        result.changes.entries.associate { (place, value) -> (place.declaration as Declaration.Content).resource.value to value }
}

/** Runs the changes [source] over [resources] holding the [stored] values. */
private suspend fun attempt(
    source: Formula,
    vararg resources: PublishedResource,
    stored: Map<String, Int> = emptyMap(),
): Attempted {
    val fixture = saidEntry("start")

    @Suppress("UNCHECKED_CAST")
    val entry = (fixture.value as EventEntry<Said>).copy(changes = Var.Computed(source))
    val publication = FormulaPublication(fixture.copy(value = entry), *resources).content()
    val values = publication.values
    val codec = StoredCodec(values.catalog, values.bindings)
    val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), DemandGrace(Duration.ZERO))
    graph.publish(publication)
    val candidate = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, protagonist("alex"), Context.EMPTY, graph.reader)
    val call = codec.encode(candidate.changes())
    val rows =
        stored.entries.associate { (id, value) ->
            val place = variableValue(ResourceIdentity<Variable<Unit, Int>>(ResourceId(id)), Unit).place
            codec.wire(place) to values.execution.encode(place.declaration as Declaration.Content, value)
        }
    val view = StoredView(rows, codec.identities(call).associateWith { "life" }, 0, true)
    return Attempted(
        waits = codec.capture(call, view, values.execution.canRefuse(codec.inputs(call)), WriteRun.first(Instant.EPOCH), values).guarded,
        result = codec.probe(call, view, WriteRun.first(Instant.EPOCH), values),
    )
}

/** A formula naming every occurrence of [names]. */
private fun everywhere(
    source: String,
    vararg names: String,
): Formula =
    Formula(
        source,
        names
            .flatMap { name ->
                Regex("\\b$name\\b").findAll(source).map { found ->
                    FormulaReference(TextSpan(found.range.first, found.range.last + 1), Ref(ResourceId(name)))
                }
            }.sortedBy { it.at.start },
    )

/** A variable's requirements judge what a whole write leaves, whoever writes it. */
val RequirementsTest by testSuite {
    val covered = rule("value >= 0", Var.Value("Insufficient funds"))

    test("a creator who adds a requirement starts without a message of their own, which is allowed") {
        val selection = TypeSelection.of(RequirementDefinition.id, mapOf(0 to int))
        val message =
            FixtureCatalog.CORE
                .startingFields(selection)
                .getValue("message")
                .unwrapNamed() as DataValue.RecordWrapper
        message.value.fields
            .single { it.name == "value" }
            .value shouldBe DataValue.StringValueWrapper("")
    }

    test("a write that leaves the purse short is refused with the creator's words and gives nothing") {
        val buy = everywhere("swords += 1\npurse -= 30", "swords", "purse")
        val short = attempt(buy, number("purse", 0, covered), number("swords", 0), stored = mapOf("purse" to 20))
        short.refusal shouldBe Refused("Insufficient funds")
        short.changes shouldBe emptyMap()

        val paid = attempt(buy, number("purse", 0, covered), number("swords", 0), stored = mapOf("purse" to 30))
        paid.refusal shouldBe null
        paid.changes shouldBe mapOf("swords" to 1, "purse" to 0)
    }

    test("only the final value counts, so a purse may be short halfway") {
        val rebate = everywhere("purse -= 30\npurse += 15", "purse")
        attempt(rebate, number("purse", 0, covered), stored = mapOf("purse" to 20)).changes shouldBe mapOf("purse" to 5)
    }

    test("a requirement compares with the value before the write, and an empty variable holds its default on either side") {
        val grows = number("xp", 10, rule("value >= previous"))
        attempt(everywhere("xp = 9", "xp"), grows).refusal shouldBe Refused("Requirement failed")
        attempt(everywhere("xp = 11", "xp"), grows).changes shouldBe mapOf("xp" to 11)
    }

    test("clearing a variable is judged as a return to its default") {
        val values = FormulaPublication(number("xp", 10, rule("value >= previous"))).content().values
        val codec = StoredCodec(values.catalog, values.bindings)
        val xp = variableValue(ResourceIdentity<Variable<Unit, Int>>(ResourceId("xp")), Unit)

        fun clear(held: Int) =
            codec
                .ledger(
                    values.execution,
                    WriteRun.first(Instant.EPOCH),
                ) { values.execution.encode(xp.place.declaration as Declaration.Content, held) }
                .evaluate(
                    object : Write {
                        override fun WriteContext.run() = clear(xp)
                    },
                )
        clear(held = 40).refusal shouldBe Refused("Requirement failed")
        clear(held = 10).refusal shouldBe null
    }

    test("the first requirement that does not hold gives the message, which can read the value too") {
        val spend = everywhere("purse -= 30", "purse")
        val purse =
            number(
                "purse",
                0,
                rule("value > -100", Var.Value("Never this deep")),
                rule("value >= 0", Var.Computed(Formula("\"You need \${0 - value} more\""))),
                rule("value >= 5", Var.Value("Keep five")),
            )
        attempt(spend, purse, stored = mapOf("purse" to 20)).refusal shouldBe Refused("You need 10 more")
    }

    test("a requirement can use a definition that reads nothing live") {
        val limit = definition("limit", int, Var.Computed<Int, DefinitionScope>(formula("50 * 2")))
        val within =
            definition(
                "within",
                functionUse(parameters = listOf("amount" to int), result = ScalarKind.BOOLEAN.use),
                Var.Value(formula("amount <= limit", "limit")),
            )
        val purse = number("purse", 0, rule("within(value)", Var.Value("Full"), "within"))
        attempt(everywhere("purse = 101", "purse"), purse, limit, within).refusal shouldBe Refused("Full")
        attempt(everywhere("purse = 100", "purse"), purse, limit, within).changes shouldBe mapOf("purse" to 100)
    }

    test("a requirement that reads another variable is never guessed, so the write is refused") {
        val purse = number("purse", 0, rule("value <= cap", names = arrayOf("cap")))
        attempt(everywhere("purse = 1", "purse"), purse, number("cap", 5)).refusal shouldBe
            Refused("A requirement could not be checked")
    }

    test("changes wait for the realm when a branch they skipped could be refused, and otherwise do not") {
        val branch = everywhere("if (false) purse -= 1", "purse")
        attempt(branch, number("purse", 0, covered)).waits shouldBe true
        attempt(branch, number("purse", 0)).waits shouldBe false
    }

    test("changes that only read a variable with requirements do not wait") {
        attempt(everywhere("score += purse", "score", "purse"), number("purse", 5, covered), number("score", 0)).waits shouldBe false
    }

    test("a variable that starts empty is judged with nothing as its value") {
        val last =
            PublishedResource(
                "last",
                VariableDefinition.id.use(listOf(ScalarKind.UNIT.use, int.nullable())),
                Variable<Unit, Int?>(
                    Ref(ResourceId("page")),
                    GraphPlacement(),
                    "last",
                    default = Var.Value(null),
                    requirements = listOf(Requirement(Var.Computed(Formula("previous == null or value != previous")))),
                ),
                export = VariableFields.default.path,
            )
        attempt(everywhere("last = 5", "last"), last).changes shouldBe mapOf("last" to 5)
        attempt(everywhere("last = 5", "last"), last, stored = mapOf("last" to 5)).refusal shouldBe Refused("Requirement failed")
        attempt(everywhere("last = null", "last"), last, stored = mapOf("last" to 5)).refusal shouldBe null
    }

    test("a limit kept beside the balance it bounds cannot be lowered below it") {
        // The placement stands for finances of a credit limit x and a balance y.
        val finances =
            PublishedResource(
                "finances",
                VariableDefinition.id.use(listOf(ScalarKind.UNIT.use, GraphPlacementDefinition.id.use())),
                Variable<Unit, GraphPlacement>(
                    Ref(ResourceId("page")),
                    GraphPlacement(),
                    "finances",
                    default = Var.Value(GraphPlacement(x = 10, y = 0)),
                    requirements = listOf(Requirement(Var.Computed(Formula("value.y >= 0 - value.x")), Var.Value("Beyond your limit"))),
                ),
                export = VariableFields.default.path,
            )
        val borrow = "finances = GraphPlacement(x = finances.x, y = finances.y - 8, width = 1, height = 1)"
        attempt(everywhere(borrow, "finances"), finances).refusal shouldBe null
        val lower = "\nfinances = GraphPlacement(x = 5, y = finances.y, width = 1, height = 1)"
        attempt(everywhere(borrow + lower, "finances"), finances).refusal shouldBe Refused("Beyond your limit")
    }
}
