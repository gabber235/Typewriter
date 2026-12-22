package com.typewritermc.realm.storage

import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.FormulaPageBuilder
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.publishToEngine
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.testing.routes.BuyFixture
import com.typewritermc.types.toResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId

private val COVERED = listOf(Requirement<Int>(Var.Computed(Formula("value >= 0")), Var.Value("Insufficient funds")))

/** A shop with one shared purse, as the realm runs writes against its current publication. */
private class Shop(
    private val store: StoredRepository,
    private val purse: ResourceIdentity<Variable<Unit, Int>>,
    private val swords: ResourceIdentity<Variable<Unit, Int>>,
    var published: ExecutionValues,
) {
    private val writer = StoredWriter(store)

    /** Puts [amount] in the purse. */
    suspend fun deposit(amount: Int) {
        val place = variableValue(purse, Unit).place
        val view = store.view("first", emptyMap())
        val row = published.encode(place.declaration as Declaration.Content, amount)
        view.set(StoredCodec(published.catalog, published.bindings).wire(place).address(), DataValue.serializer.toJson(row))
        store.commit(StoredSubmission("bank", 1), view.result()) shouldBe StoredCommit.Decided(Committed)
    }

    /** Buys a sword for 20, running [beforeCommit] once the write was evaluated for the first time. */
    suspend fun buy(
        engine: String,
        beforeCommit: suspend () -> Unit = {},
    ): Decision {
        var first = true
        return writer.submit(StoredSubmission(engine, 1), "first", emptyMap()) {
            val values = published
            val codec = StoredCodec(values.catalog, values.bindings)
            execute(codec, codec.encode(BuyFixture(purse, swords, 20)), WriteRun.first(), values)
            if (first) {
                first = false
                beforeCommit()
            }
        }
    }

    fun held(variable: ResourceIdentity<Variable<Unit, Int>>): Any? {
        val place = variableValue(variable, Unit).place
        val row = store.get(StoredCodec(published.catalog, published.bindings).wire(place).address()) ?: return null
        return published.decode(place.declaration as Declaration.Content, DataValue.serializer.fromJson(row))
    }
}

private fun FormulaPageBuilder.shop() {
    variable("purse", requirements = COVERED)
    variable("swords")
}

/** This publication as it was before anyone wrote a requirement. */
private fun ExecutionValues.withoutRequirements() =
    ExecutionValues(
        records,
        exports.mapValues { (_, export) ->
            when (export) {
                is CompiledExport.StoredWrapper -> CompiledExport.StoredWrapper(export.value.copy(requirements = null))
                else -> export
            }
        },
        catalog,
        bindings,
        functions,
        typeNames,
        typeExtensions,
    )

private fun variable(id: ResourceId) = ResourceIdentity<Variable<Unit, Int>>(id.toResourceId())

/** The realm decides each write on the values and the publication it commits against. */
val VariableRequirementsTest by testSuite {
    suspend fun published(
        name: String,
        body: suspend RealmFixture.(purse: ResourceId, swords: ResourceId, ExecutionValues) -> Unit,
    ) = withSetup(setup(name) { formulaPage { shop() } }, catalog = routeFixtureCatalog) { demo ->
        settle()
        body(demo.named("purse"), demo.named("swords"), publishToEngine().execution)
    }

    test("of two purchases the purse covers once, one is refused and hands out nothing") {
        published("race") { purse, swords, execution ->
            storedDatabase("first") { store ->
                val shop = Shop(store, variable(purse), variable(swords), execution)
                shop.deposit(30)
                val decisions =
                    coroutineScope {
                        listOf("left", "right").map { engine -> async { shop.buy(engine) } }.map { it.await() }
                    }
                decisions.toSet() shouldBe setOf(Committed, Refused("Insufficient funds"))
                shop.held(variable(purse)) shouldBe 10
                shop.held(variable(swords)) shouldBe 1
            }
        }
    }

    test("a purchase that read an older balance is judged again on the new one") {
        published("reread") { purse, swords, execution ->
            storedDatabase("first") { store ->
                val shop = Shop(store, variable(purse), variable(swords), execution)
                shop.deposit(30)
                shop.buy("left") { shop.buy("right") shouldBe Committed } shouldBe Refused("Insufficient funds")
                shop.held(variable(swords)) shouldBe 1
            }
        }
    }

    test("a requirement published while a write is under way already counts for it") {
        published("before") { purse, swords, strict ->
            storedDatabase("first") { store ->
                val shop = Shop(store, variable(purse), variable(swords), strict.withoutRequirements())
                shop.deposit(10)
                shop.buy("second") {
                    shop.published = strict
                    store.publication("second")
                } shouldBe Refused("Insufficient funds")
                shop.held(variable(purse)) shouldBe 10
                shop.held(variable(swords)) shouldBe null
            }
        }
    }

    test("a Kotlin write waits for the realm when it was given a variable with requirements") {
        published("waits") { purse, swords, execution ->
            val codec = StoredCodec(execution.catalog, execution.bindings)
            val inputs = codec.inputs(codec.encode(BuyFixture(variable(purse), variable(swords), 20)))
            execution.canRefuse(inputs) shouldBe true
            execution.withoutRequirements().canRefuse(inputs) shouldBe false
        }
    }
}
