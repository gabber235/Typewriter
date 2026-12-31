package com.typewritermc.engine.overrides

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.VariableEventEntry
import com.typewritermc.engine.events.VariableEventEntryDefinition
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.SaidDefinition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.override
import com.typewritermc.engine.values.testing.text
import com.typewritermc.engine.values.testing.variable
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Thing
import com.typewritermc.identity.restsOn
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Place
import com.typewritermc.stored.Refused
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.TellOverrides
import com.typewritermc.stored.ToldOverrides
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteEvaluation
import com.typewritermc.stored.serverOn
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.Type
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import skirout.editor.v1.type_catalog.DataValue

private val alex = protagonist("alex")
private val sam = protagonist("sam")
private val player = listOf(Parameter("protagonist", Type(ProtagonistDefinition.id.use())))

/** An event that follows the variable [of] while [condition] holds. */
private fun follows(
    of: String,
    condition: Formula? = null,
) = PublishedResource(
    "follows $of",
    VariableEventEntryDefinition.id.use(listOf(SaidDefinition.id.use(), int)),
    VariableEventEntry<Any, Any>(
        page = Ref(ResourceId("sequence")),
        name = "follows $of",
        placement = GraphPlacement(),
        variable = Ref(ResourceId(of)),
        condition = condition?.let { Var.Computed(it) } ?: Var.Value(true),
    ),
)

/** An engine that holds alex and sam, beside a realm that keeps what it tells. */
@OptIn(ExperimentalCoroutinesApi::class)
private class Telling(
    private val scope: TestScope,
) : AutoCloseable {
    private val events = EventHarness(held = setOf(alex, sam))
    private val rows = mutableMapOf<Place, Any?>()

    /** The lifetimes the realm gave whoever it knows. */
    private val lifetimes = MutableStateFlow(listOf(events.engine, alex, sam).associateWith { "first" })
    private val telling =
        OverrideTelling(
            events.engine,
            events.graph,
            object : Submissions {
                override suspend fun submit(write: Write): Attempt {
                    if (write is TellOverrides) tells++
                    if (refuses) return Refused("The realm is not in the mood")
                    val result = WriteEvaluation(rows::get).evaluate(write)
                    rows += result.changes
                    return result.refusal ?: Committed
                }

                override suspend fun submit(write: GuardedWrite): Decision = error("Nothing here is guarded")
            },
            lifetimes.map { known -> { owner: Identity -> known[owner] } },
        )
    private val following = scope.backgroundScope.launch { telling.follow() }

    /** How often the realm was told what overrides make of something. */
    var tells = 0
        private set

    /** Whether the realm refuses whatever it is told. */
    var refuses = false

    /** Whether the realm knows that this server is on. */
    val isOn: Boolean get() = rows[serverOn(events.engine).place] != null

    /** What the realm knows by now, by variable and player: the number it reads as, and none once that does not count. */
    val told: Map<Pair<String, Protagonist?>, String?>
        get() =
            rows.values.filterIsInstance<ToldOverrides>().associate { row ->
                val of = row.of as Thing<*>
                val value = row.values.getValue("").value
                (of.variable.value to of.restsOn.filterIsInstance<Protagonist>().singleOrNull()) to
                    (DataValue.serializer.fromJsonCode(value) as DataValue.IntegerWrapper).value.takeIf { row.by.isNotEmpty() }
            }

    suspend fun publish(vararg resources: PublishedResource) {
        val content = FormulaPublication(*resources).content()
        events.publish(content)
        // The realm answered that nothing is saved. Until then a server does not know what an override changes.
        val codec = StoredCodec(content.values.catalog, content.values.bindings)
        val places =
            resources.filter { it.value is Variable<*, *> }.map {
                codec.wire(variableValue(ResourceIdentity<Variable<Unit, Any>>(ResourceId(it.id)), Unit).place)
            }
        events.stored(places.flatMapTo(hashSetOf()) { listOf(it, it.copy(keys = emptyList())) }, emptyMap())
        settle()
    }

    /** The realm gives [owner], or the server itself, another [lifetime], which ends everything told about them, or none. */
    fun lives(
        lifetime: String?,
        owner: Identity = events.engine,
    ) {
        rows.keys.removeIf { place -> (rows[place] as? ToldOverrides)?.let { owner in it.of.restsOn || owner == events.engine } == true }
        lifetimes.update { if (lifetime == null) it - owner else it + (owner to lifetime) }
        scope.runCurrent()
    }

    suspend fun leave(protagonist: Protagonist) {
        events.leave(protagonist)
        settle()
    }

    suspend fun settle() {
        events.settled()
        telling.settle()
        scope.runCurrent()
    }

    suspend fun stop() = following.cancelAndJoin()

    override fun close() {
        telling.close()
        events.close()
    }
}

/** What a server tells the realm about its overrides, which the realm cannot work out itself. */
@OptIn(GeneratedSdkApi::class, ExperimentalCoroutinesApi::class)
val OverrideTellingTest by testSuite {
    val wall = override("wall", "armor", int, formula("value + 2"))

    fun raised(by: Int) = override("raised", "damage", int, formula("value + $by"))

    test("what an override makes of a variable that an event follows is told once, and again only when that is different") {
        runTest {
            Telling(this).use { server ->
                server.publish(variable("damage", int, 1), raised(5), follows("damage"))
                server.told shouldBe mapOf(("damage" to null) to "6")
                server.isOn shouldBe true
                val tells = server.tells
                server.settle()
                server.tells shouldBe tells

                server.publish(variable("damage", int, 1), raised(7), follows("damage"))
                server.told shouldBe mapOf(("damage" to null) to "8")
                server.publish(variable("damage", int, 1), follows("damage"))
                server.told shouldBe emptyMap()
            }
        }
    }

    test("a variable is told when only the condition of an event asks for it, and never when nothing the realm runs does") {
        runTest {
            Telling(this).use { server ->
                val asks = follows("score", formula("damage > 3", "damage"))
                server.publish(variable("damage", int, 1), variable("score", int, 0), raised(5), asks)
                server.told shouldBe mapOf(("damage" to null) to "6")
            }
            Telling(this).use { server ->
                server.publish(variable("damage", int, 1), variable("score", int, 0), raised(5), follows("score"))
                server.told shouldBe emptyMap()
                server.isOn shouldBe false
            }
        }
    }

    test("a value of each player is told for those who are here, and counts no longer once they left") {
        runTest {
            Telling(this).use { server ->
                server.publish(variable("damage", int, 1, player), raised(5), follows("damage"))
                server.told shouldBe mapOf(("damage" to alex) to "6", ("damage" to sam) to "6")
                server.leave(sam)
                server.told shouldBe mapOf(("damage" to alex) to "6", ("damage" to sam) to null)
            }
        }
    }

    test("nothing is told about someone the realm does not know yet, and all of it again once their lifetime is another") {
        runTest {
            Telling(this).use { server ->
                val everyone = mapOf<Pair<String, Protagonist?>, String?>(("damage" to alex) to "6", ("damage" to sam) to "6")
                server.lives(null, owner = sam)
                server.publish(variable("damage", int, 1, player), raised(5), follows("damage"))
                server.told shouldBe everyone - ("damage" to sam)
                server.lives("second", owner = sam)
                server.told shouldBe everyone
                server.lives("third", owner = sam)
                server.told shouldBe everyone
                server.lives(null)
                server.told shouldBe emptyMap()
                server.lives("second")
                server.told shouldBe everyone
            }
        }
    }

    test("what the realm refused is told again with the next change") {
        runTest {
            Telling(this).use { server ->
                server.refuses = true
                server.publish(variable("damage", int, 1), variable("armor", int, 1), raised(5), follows("damage"))
                server.told shouldBe emptyMap()
                server.refuses = false
                server.publish(variable("damage", int, 1), variable("armor", int, 1), raised(5), wall, follows("damage"), follows("armor"))
                server.told shouldBe mapOf(("damage" to null) to "6", ("armor" to null) to "3")
            }
        }
    }

    test("an override of every shop tells nothing, and one that says which shop does") {
        runTest {
            val shop = listOf(Parameter("shop", Type(text)))
            Telling(this).use { server ->
                val smith = override("smith", "damage", int, formula("value + 1"), lines = mapOf(0 to (text to formula("\"smith\""))))
                server.publish(variable("damage", int, 1, shop), raised(5), follows("damage"))
                server.told shouldBe emptyMap()
                // The one for the smith says which shop to look at, where the other one counts as well.
                server.publish(variable("damage", int, 1, shop), raised(5), smith, follows("damage"))
                server.told shouldBe mapOf(("damage" to null) to "7")
            }
        }
    }

    test("a server that stops says so, so nothing it told counts any longer") {
        runTest {
            Telling(this).use { server ->
                server.publish(variable("damage", int, 1), raised(5), follows("damage"))
                server.isOn shouldBe true
                server.stop()
                server.isOn shouldBe false
            }
        }
    }
}
