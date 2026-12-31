package com.typewritermc.engine.delivery

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.events.TickEnds
import com.typewritermc.engine.events.VariableChanged
import com.typewritermc.engine.events.VariableChangedVariableEventEntry_startHandler
import com.typewritermc.engine.events.VariableEventEntry
import com.typewritermc.engine.events.VariableEventEntryDefinition
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.completeForEach
import com.typewritermc.engine.events.runsForPlayer
import com.typewritermc.engine.events.testing.ManualTicks
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.EngineFormulas
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.StepEntry
import com.typewritermc.engine.values.testing.StepEntryFields
import com.typewritermc.engine.values.testing.fillingIn
import com.typewritermc.engine.values.testing.fixtureFormulas
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.inputId
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.pagedBook
import com.typewritermc.engine.values.testing.reading
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.EnginePart
import com.typewritermc.events.Origin
import com.typewritermc.events.Triggered
import com.typewritermc.events.emit
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.library.BookContext
import com.typewritermc.live.liveReader
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.test.TestScope
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import kotlin.time.Duration.Companion.seconds

/** A link that fills in a player another engine holds takes the chain to that engine. */
val StepsElsewhereTest by testSuite {
    test("the entry runs where its player is, with all the chain knows, and so does what is behind it") {
        Servers(testScope).use { servers ->
            val (killer, victim) = servers.sessions.player() to servers.sessions.player()
            val (here, there) = servers.start("engine-a", killer) to servers.start("engine-b", victim)
            val many = formula("amount > 5").reading("amount", producer = "theirs", output = inputId(1))
            val greeted = formula("start.event.message == \"hello\"", "start")
            servers.publish(
                victim.protagonist,
                saidEntry("start", next = listOf("first")),
                stepEntry("first", next = listOf("own", "theirs")).fillingIn(1, player to "partner()", int to "25"),
                stepEntry("own"),
                stepEntry("theirs", inputs = mapOf("protagonist" to player, "amount" to int), next = listOf("behind", "polite")),
                stepEntry("behind", condition = Var.Computed(many)),
                stepEntry("polite", condition = Var.Computed(greeted)),
            )

            servers.says(killer, here)

            here.steps.runs shouldContainExactly listOf("first" to killer.protagonist, "own" to killer.protagonist)
            there.steps.runs shouldContainExactlyInAnyOrder listOf("theirs", "behind", "polite").map { it to victim.protagonist }
        }
    }

    test("a chain that is on its way while its creator publishes goes on by the links of then, also to a player elsewhere") {
        val theirs = arrayOf(stepEntry("theirs", inputs = mapOf("protagonist" to player), next = listOf("behind")), stepEntry("behind"))
        val start = saidEntry("start", next = listOf("first")).fillingIn(0, int, "25")
        val asks = mapOf("amount" to int)
        val before = arrayOf(start, stepEntry("first", inputs = asks), *theirs)
        for ((what, later) in listOf(
            "with another link" to
                listOf(start, stepEntry("first", inputs = asks, next = listOf("theirs")).fillingIn(0, player, "partner()")),
            "without its event" to listOf(stepEntry("first", inputs = asks, next = listOf("theirs")).fillingIn(0, player, "partner()")),
            "without an input" to
                listOf(
                    saidEntry("start", next = listOf("first")),
                    stepEntry("first", next = listOf("theirs")).fillingIn(0, player, "partner()"),
                ),
        )) {
            Servers(testScope).use { servers ->
                val (killer, victim) = servers.sessions.player() to servers.sessions.player()
                val here =
                    servers.start("engine-a", killer) {
                        servers.publish(victim.protagonist, *later.toTypedArray(), *theirs)
                        it.complete()
                    }
                val there = servers.start("engine-b", victim)
                servers.publish(victim.protagonist, *before)

                servers.says(killer, here)

                withClue(what) { there.steps.names shouldContainExactly listOf("theirs", "behind") }
            }
        }
    }

    test("going on for each player of a list goes by the links that are published by then, wherever each of them is") {
        Servers(testScope).use { servers ->
            val (killer, victim) = servers.sessions.player() to servers.sessions.player()

            fun publish(next: String) =
                servers.publish(
                    victim.protagonist,
                    saidEntry("start", next = listOf("each")),
                    stepEntry("each", next = listOf(next)),
                    stepEntry("first"),
                    stepEntry("second"),
                    catalog = FixtureCatalog(dynamics = listOf(ForEachPlayer)),
                )
            val each: suspend (Triggered<StepEntry>) -> Unit = {
                if (it.event.entry.name == "each") {
                    publish("second")
                    it.completeForEach(listOf(victim, killer).map(Session::protagonist))
                } else {
                    it.complete()
                }
            }
            val (here, there) = listOf(killer, victim).mapIndexed { index, held -> servers.start("engine-$index", held, onStep = each) }
            publish("first")

            servers.says(killer, here)

            here.steps.runs shouldContainExactly listOf("each", "second").map { it to killer.protagonist }
            there.steps.runs shouldContainExactly listOf("second" to victim.protagonist)
        }
    }

    test("a way for a player on no engine ends, and the ways beside it go on") {
        Servers(testScope).use { servers ->
            val (killer, gone) = servers.sessions.player() to servers.sessions.player()
            val here = servers.start("engine-a", killer)
            servers.publish(
                gone.protagonist,
                saidEntry("start", next = listOf("first")),
                stepEntry("first", next = listOf("theirs", "own")).fillingIn(0, player, "partner()"),
                stepEntry("theirs", inputs = mapOf("protagonist" to player), next = listOf("behind")),
                stepEntry("behind"),
                stepEntry("own"),
            )

            servers.says(killer, here)

            here.steps.names shouldContainExactly listOf("first", "own")
        }
    }

    test("going on for each player of a list, each way runs where its player is, also into an entry that asks for nobody") {
        Servers(testScope).use { servers ->
            val (killer, victim, gone) = List(3) { servers.sessions.player() }
            val each: suspend (Triggered<StepEntry>) -> Unit = {
                if (it.event.entry.name == "each") {
                    it.completeForEach(listOf(gone, victim, killer).map(Session::protagonist))
                } else {
                    it.complete()
                }
            }
            val (here, there) = listOf(killer, victim).mapIndexed { index, held -> servers.start("engine-$index", held, onStep = each) }
            servers.publish(
                victim.protagonist,
                saidEntry("start", next = listOf("each")),
                stepEntry("each", next = listOf("first")),
                stepEntry("first"),
                catalog = FixtureCatalog(dynamics = listOf(ForEachPlayer)),
            )

            servers.says(killer, here)

            here.steps.runs shouldContainExactly listOf("each", "first").map { it to killer.protagonist }
            there.steps.runs shouldContainExactly listOf("first" to victim.protagonist)
        }
    }

    test("the book and the condition of the entry are asked where its player is") {
        Servers(testScope).use { servers ->
            val (killer, victim) = servers.sessions.player() to servers.sessions.player()
            val (here, there) = servers.start("engine-a", killer) to servers.start("engine-b", victim)
            val victims: Var<Boolean, BookContext> = Var.Computed(formula("protagonist == partner()"))
            val others: Var<Boolean, BookContext> = Var.Computed(formula("protagonist != partner()"))
            val asks = mapOf("protagonist" to player, "amount" to int)
            val rich = formula("amount > 5").reading("amount", producer = "poor", output = inputId(1))
            servers.publish(
                victim.protagonist,
                *pagedBook("open", Var.Value(true)),
                *pagedBook("victims", victims),
                *pagedBook("others", others),
                saidEntry("start", page = "open page", next = listOf("first")),
                stepEntry("first", page = "open page", next = listOf("welcome", "barred", "poor", "own"))
                    .fillingIn(0, player to "partner()", int to "1")
                    .fillingIn(1, player to "partner()", int to "1")
                    .fillingIn(2, player to "partner()", int to "1"),
                stepEntry("welcome", page = "victims page", inputs = asks),
                stepEntry("barred", page = "others page", inputs = asks),
                stepEntry("poor", page = "open page", inputs = asks, condition = Var.Computed(rich)),
                stepEntry("own", page = "others page"),
            )

            servers.says(killer, here)

            here.steps.names shouldContainExactly listOf("first", "own")
            there.steps.names shouldContainExactly listOf("welcome")
        }
    }

    test("a player on several engines gets the entry once, on the first of them that can run it") {
        Servers(testScope).use { servers ->
            val (killer, victim) = servers.sessions.player() to servers.sessions.player()
            val here = servers.start("engine-a", killer)
            val panel = servers.start("engine-b", victim, runsSteps = false)
            servers.sessions.store.advance(1.seconds)
            val game = servers.start("engine-c", victim.also("game"))
            servers.sessions.store.advance(1.seconds)
            val other = servers.start("engine-d", victim.also("other"))
            servers.publish(
                victim.protagonist,
                saidEntry("start", next = listOf("first")),
                stepEntry("first", next = listOf("theirs")).fillingIn(0, player, "partner()"),
                stepEntry("theirs", inputs = mapOf("protagonist" to player)),
            )

            servers.says(killer, here)

            listOf(panel, game, other).map { it.steps.names } shouldContainExactly listOf(emptyList(), listOf("theirs"), emptyList())
        }
    }

    test("a chain that comes to a server starts its entries there as often as the server it began on would") {
        Servers(testScope).use { servers ->
            val (alex, steve) = servers.sessions.player() to servers.sessions.player()
            val victim = servers.sessions.player()
            val event =
                VariableEventEntry<Unit, Int>(
                    Ref(ResourceId("sequence")),
                    "sold",
                    GraphPlacement(),
                    Ref(ResourceId("sales")),
                    triggers = links(listOf("first")),
                )
            val changed = TestSource(VariableChanged::class, VariableEventEntry::class)
            val said = plainSource(Said::class)
            val (hereTicks, thereTicks) = ManualTicks() to ManualTicks()
            val started = listOf(changed, said, VariableChangedVariableEventEntry_startHandler())
            val here = servers.start("engine-a", alex, ticks = hereTicks, parts = started)
            servers.sessions.joined(here.engine.engine, steve)
            val there = servers.start("engine-b", victim, ticks = thereTicks)
            servers.publish(
                victim.protagonist,
                PublishedResource("sold", VariableEventEntryDefinition.id.use(listOf(ScalarKind.UNIT.use, int)), event),
                saidEntry("start", next = listOf("theirs")).fillingIn(0, player, "partner()"),
                stepEntry("first", next = listOf("theirs")).fillingIn(0, player, "partner()"),
                stepEntry("theirs", inputs = mapOf("protagonist" to player), next = listOf("left", "right")),
                stepEntry("left", next = listOf("behind")),
                stepEntry("right", next = listOf("behind")),
                stepEntry("behind"),
            )

            val sold = ResourceIdentity<Entry>(ResourceId("sold"))

            fun says(player: Session) = said.fire(Said(player.protagonist, "hello"), Origin(player, player.protagonist.principal))
            val cases =
                listOf<Pair<Int, () -> Unit>>(
                    1 to { repeat(2) { says(alex) } },
                    2 to { listOf(alex, steve).forEach(::says) },
                    2 to { repeat(2) { changed.fire(VariableChanged(event, sold, protagonist = null)) } },
                )
            for ((times, happens) in cases) {
                there.steps.names.clear()
                happens()
                for (ticks in listOf(hereTicks, thereTicks)) {
                    repeat(5) {
                        ticks.end()
                        servers.sessions.store.advance(1.seconds)
                    }
                }

                val once = listOf("theirs", "left", "right", "behind", "behind")
                there.steps.names shouldContainExactlyInAnyOrder List(times) { once }.flatten()
            }
        }
    }

    test("a slow entry on one engine of a player holds up nothing on another") {
        Servers(testScope).use { servers ->
            val (killer, victim) = servers.sessions.player() to servers.sessions.player()
            val here = servers.start("engine-a", killer)
            val finished = CompletableDeferred<Unit>()
            val slow =
                servers.start("engine-b", victim) {
                    finished.await()
                    it.complete()
                }
            servers.sessions.store.advance(1.seconds)
            val other = servers.start("engine-c", victim.also("other"))
            servers.publish(
                victim.protagonist,
                saidEntry("start", next = listOf("first")),
                stepEntry("first", next = listOf("theirs")).fillingIn(0, player, "partner()"),
                stepEntry("theirs", inputs = mapOf("protagonist" to player)),
            )

            servers.says(killer, here)
            slow.steps.names shouldContainExactly listOf("theirs")
            servers.says(victim, here)

            other.engine.heard shouldContainExactly listOf("hello")
            finished.complete(Unit)
        }
    }
}

private val player = ProtagonistDefinition.id.use()

/** Has the links of every step give a player, as those of an entry that goes on for each of a list do. */
private object ForEachPlayer : DynamicProvider {
    override fun Dynamics.register() = runsForPlayer(StepEntryFields.triggers)
}

private fun Session.also(id: String) = Session(protagonist, SessionId(id))

/** Engines of one realm that run the same publication. */
private class Servers(
    scope: TestScope,
) : AutoCloseable {
    val sessions = SessionHarness(KeyValueStore.Memory(scope))
    private val started = mutableListOf<Server>()

    /** An engine that holds [session]. One that does not [run steps][runsSteps] has no rule for them, as the panel has none. Each step does [onStep]. */
    suspend fun start(
        id: String,
        session: Session,
        runsSteps: Boolean = true,
        ticks: TickEnds? = null,
        parts: List<EnginePart> = emptyList(),
        onStep: suspend (Triggered<StepEntry>) -> Unit = { it.complete() },
    ): Server {
        if (started.isEmpty()) sessions.createBucket()
        val steps = StepsReached(onStep)
        val rules = listOfNotNull(Event_startHandler(), steps.handler.takeIf { runsSteps })
        val engine = DeliveryEngine.start(sessions, id, parts = rules + parts, ticks = ticks)
        sessions.joined(engine.engine, session)
        return Server(engine, steps).also(started::add)
    }

    /** Applies [resources] on every engine, whose formulas call [partner] with `partner()`. */
    fun publish(
        partner: Protagonist,
        vararg resources: PublishedResource,
        catalog: FixtureCatalog = FixtureCatalog.CORE,
    ) {
        val signature = FunctionTypeTemplate(context = emptyList(), parameters = emptyList(), result = player.toTemplate())
        val reader = liveReader("partner", signature) { fromKotlin(partner, signature.result) }
        val formulas = EngineFormulas(fixtureFormulas.functions + ("partner" to listOf(reader)), fixtureFormulas.typeNames)
        started.forEach { it.engine.runtime.publish(FormulaPublication(*resources, catalog = catalog).content(formulas)) }
    }

    /** The player of [session] says hello on [server], and all that follows from it happens. */
    suspend fun says(
        session: Session,
        server: Server,
    ) {
        server.engine.runtime.emit(Said(session.protagonist, "hello"))
        sessions.store.advance(2.seconds)
    }

    override fun close() = sessions.close()
}

private class Server(
    val engine: DeliveryEngine,
    val steps: StepsReached,
)
