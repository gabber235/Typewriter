package com.typewritermc.engine.events

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.LivePlayers
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.originOf
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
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
import com.typewritermc.engine.values.testing.link
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.reading
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.engine.values.testing.text
import com.typewritermc.events.Context
import com.typewritermc.events.HasChat
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Output
import com.typewritermc.events.Param
import com.typewritermc.events.RecordScope
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.emit
import com.typewritermc.events.ruleType
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.Var
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.liveReader
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Kept
import com.typewritermc.stored.Local
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.Write
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.integer
import com.typewritermc.types.nullable
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.typed_value.PortableValue
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import kotlin.reflect.typeOf

/** How an entry's links lead a chain on to the entries they point at. */
val TriggerableTest by testSuite {
    val alex = protagonist("alex")
    val steve = protagonist("steve")

    test("an advanced local chain never reopens and only a synchronous refusal selects the alternative") {
        val history = mutableListOf<String>()
        val pending = CompletableDeferred<Decision>()

        suspend fun route(attempt: Attempt) =
            attempt.advance(next = { history += "continue" }, refused = { history += "${it.stage}: ${it.message}" })

        route(Local(pending))
        pending.complete(Refused("late"))
        route(Refused("guard"))
        history shouldContainExactly listOf("continue", "Changes: guard")
    }

    fun producer(id: String) = ResourceIdentity<StepEntry>(ResourceId(id))
    val amount = Output<Int>("amount", typeOf<Int>())
    val note = Output<String>("note", typeOf<String>())
    val heard = Output<String>("heard", typeOf<String>()).of("go")
    val giving = FixtureCatalog(dynamics = listOf(StepOutputs))
    val paying = Changes("paying", "changes", emptyMap())

    /**
     * What came of one chain through a step named "crossing" that ran [action]: the steps after it, the refusal and the
     * amount and note each found, what the player was told, and the writes the step handed in, which are all refused.
     */
    class Crossing(
        private val refusedLinks: List<String>,
        private val action: suspend (Triggered<StepEntry>) -> Unit,
    ) {
        val steps = CopyOnWriteArrayList<String>()
        val refusals = CopyOnWriteArrayList<Refusal?>()
        val amounts = CopyOnWriteArrayList<Int?>()
        val notes = CopyOnWriteArrayList<String?>()
        val writes = RefusedWrites("The purse is empty")
        val players = LivePlayers(alex)

        suspend fun run(): Crossing {
            val said = plainSource(Said::class)
            val reached =
                StepsReached { step ->
                    if (step.event.entry.name == "crossing") return@StepsReached action(step)
                    steps += step.event.entry.name
                    refusals += step.context.output(producer("crossing"), refusalOutput)
                    amounts += step.context.output(producer("crossing"), amount)
                    notes += step.context.output(producer("crossing"), note)
                }
            EventHarness(said, Event_startHandler(), reached.handler, players, writes = writes).use { events ->
                events.publish(
                    FormulaPublication(
                        saidEntry("start", next = listOf("crossing")),
                        stepEntry("crossing", next = listOf("landed"), refused = refusedLinks, changes = Var.Value(paying)),
                        stepEntry("landed"),
                        stepEntry("stranded"),
                        catalog = giving,
                    ).content(),
                )
                said.fire(Said(alex, "go"), originOf(alex))
                repeat(3) { events.tick() }
            }
            return this
        }
    }

    test("a step whose action is refused makes no changes and goes on through its refused links, which read why") {
        val crossing = Crossing(listOf("stranded")) { it.refuse("The ferry is full", heard, amount.of(3)) }.run()

        crossing.steps shouldContainExactly listOf("stranded")
        crossing.refusals shouldContainExactly listOf(Refusal("The ferry is full", RefusalStage.Action))
        crossing.amounts shouldContainExactly listOf(3)
        crossing.writes.asked shouldBe 0
        crossing.players.lines(alex) shouldBe emptyList()
    }

    test("a step whose changes are refused says that its action was done, and still gives what the action gave") {
        val crossing = Crossing(listOf("stranded")) { it.complete(heard, amount.of(3)) }.run()

        crossing.steps shouldContainExactly listOf("stranded")
        crossing.refusals shouldContainExactly listOf(Refusal("The purse is empty", RefusalStage.Changes))
        crossing.amounts shouldContainExactly listOf(3)
        crossing.writes.asked shouldBe 1
        crossing.players.lines(alex) shouldBe emptyList()
    }

    test("without refused links a refusal is told to the player and the chain ends") {
        val action = Crossing(emptyList()) { it.refuse("The ferry is full", heard) }.run()
        val changes = Crossing(emptyList()) { it.complete(heard) }.run()

        action.steps shouldBe emptyList()
        action.players.lines(alex) shouldContainExactly listOf("The ferry is full")
        changes.steps shouldBe emptyList()
        changes.players.lines(alex) shouldContainExactly listOf("The purse is empty")
    }

    test("what a step's links do not declare, or do not get, fails it before it makes changes or starts a link") {
        val undeclared = Output<Int>("surprise", typeOf<Int>())
        val mistyped = Output<String>("amount", typeOf<String>())
        val wrong =
            listOf<suspend (Triggered<StepEntry>) -> Unit>(
                { it.complete(heard, undeclared.of(3)) },
                // Every link gives what was heard.
                { it.complete(amount.of(3)) },
                { it.complete(heard, mistyped.of("three")) },
                // Only the links it goes on through when all went well declare a note.
                { it.refuse("The ferry is full", heard, note.of("later")) },
                { step -> step.complete(step.triggers(), heard, undeclared.of(3)) { it } },
            )

        wrong.forEach { action ->
            val crossing = Crossing(listOf("stranded"), action).run()

            crossing.steps shouldBe emptyList()
            crossing.writes.asked shouldBe 0
            crossing.players.lines(alex) shouldBe emptyList()
        }
    }

    test("a refusal of the changes passes on only what the refused links declare") {
        val crossing = Crossing(listOf("stranded")) { it.complete(heard, amount.of(3), note.of("kept")) }.run()

        crossing.steps shouldContainExactly listOf("stranded")
        crossing.amounts shouldContainExactly listOf(3)
        crossing.notes shouldContainExactly listOf(null)
    }

    test("an unexpected failure is no refusal: no link starts, no changes are made and the player is told nothing") {
        val crossing = Crossing(listOf("stranded")) { error("the dock is gone") }.run()

        crossing.steps shouldBe emptyList()
        crossing.writes.asked shouldBe 0
        crossing.players.lines(alex) shouldBe emptyList()
    }

    test("the event reaches the steps after its entry as what that entry produced, and not as their own input") {
        val said = plainSource(Said::class)
        val contexts = CopyOnWriteArrayList<Context>()
        val reached = StepsReached { step -> contexts += step.context }
        EventHarness(said, Event_startHandler(), reached.handler).use { events ->
            events.publish(FormulaPublication(saidEntry("start", next = listOf("reward")), stepEntry("reward")).content())
            said.fire(Said(alex, "hello"), originOf(alex))
            repeat(2) { events.tick() }
        }

        val context = contexts.single()
        val start = ResourceIdentity<EventEntry<Said>>(ResourceId("start"))
        context.output(start, eventOutput(Said::class)) shouldBe Said(alex, "hello")
        context.inputs shouldBe emptyMap()
    }

    test("a loop that leaves through another link takes along only what its last visit gave") {
        val said = plainSource(Said::class)
        val gate = producer("gate")
        val found = CopyOnWriteArrayList<List<Any?>>()
        val reached =
            StepsReached { step ->
                found += listOf(amount, note, refusalOutput).map { step.context.output(gate, it) }
                when {
                    step.event.entry.name != "gate" -> Unit
                    found.size == 1 -> step.complete(heard, amount.of(1), note.of("again"))
                    else -> step.refuse("enough", heard, amount.of(2))
                }
            }
        EventHarness(said, Event_startHandler(), reached.handler).use { events ->
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("gate")),
                    stepEntry("gate", next = listOf("gate"), refused = listOf("done")),
                    stepEntry("done"),
                    catalog = giving,
                ).content(),
            )
            said.fire(Said(alex, "go"), originOf(alex))
            repeat(4) { events.tick() }
        }

        found shouldContainExactly
            listOf(
                listOf(null, null, null),
                listOf(1, "again", null),
                listOf(2, null, Refusal("enough", RefusalStage.Action)),
            )
    }

    /** The steps a chain reaches in a publication of [resources], in order, where a step does [action] and then goes on. */
    suspend fun chain(
        vararg resources: PublishedResource,
        catalog: FixtureCatalog = FixtureCatalog.CORE,
        coins: AtomicInteger = AtomicInteger(),
        writes: Submissions? = null,
        action: suspend (Triggered<StepEntry>) -> Unit = { it.complete() },
    ): List<String> {
        val said = plainSource(Said::class)
        val reached = StepsReached(action)
        EventHarness(said, Event_startHandler(), reached.handler, writes = writes).use { events ->
            val formulas = catalog.formulas
            val purse = formulas.functions + ("coins" to listOf(purse(coins)))
            val content = FormulaPublication(saidEntry("start", next = listOf("first")), *resources, catalog = catalog)
            events.publish(content.content(EngineFormulas(purse, formulas.typeNames, formulas.literals)))
            said.fire(Said(alex, "go"), originOf(alex))
            // One tick per link level: each start a link fires runs at the next tick end.
            repeat(4) { events.tick() }
        }
        return reached.names
    }

    fun met(source: String) = Var.Computed<Boolean, InteractionContext>(formula(source))

    test("what an entry does never opens another way out of the entry before it, by a link's condition or an entry's own") {
        // Buying takes the coins the player had, which may not make them too poor to buy as well.
        val enough = met("coins >= 100")
        val tooFew = met("coins < 100")
        val byLink =
            arrayOf(
                stepEntry("first", triggers = listOf(link("buy sword", enough), link("too poor", tooFew))),
                stepEntry("buy sword"),
                stepEntry("too poor"),
            )
        val byEntry =
            arrayOf(
                stepEntry("first", next = listOf("buy sword", "too poor")),
                stepEntry("buy sword", condition = enough),
                stepEntry("too poor", condition = tooFew),
            )

        listOf(byLink, byEntry).forEach { smith ->
            val coins = AtomicInteger(100)
            val pay: suspend (Triggered<StepEntry>) -> Unit = {
                if (it.event.entry.name == "buy sword") coins.addAndGet(-100)
                it.complete()
            }

            chain(*smith, coins = coins, action = pay) shouldContainExactly listOf("first", "buy sword")
            chain(*smith, coins = coins, action = pay) shouldContainExactly listOf("first", "too poor")
        }
    }

    test("the condition of a link reads what its entry gave and changed") {
        val coins = AtomicInteger(100)
        val pays =
            object : Submissions {
                override suspend fun submit(write: Write): Attempt = Committed.also { coins.addAndGet(-100) }

                override suspend fun submit(write: GuardedWrite): Decision = error("Nothing here is guarded.")
            }
        val gave = formula("(amount ?: 0) == 3").reading("amount", producer = "first", output = "amount")

        chain(
            stepEntry(
                "first",
                changes = Var.Value(paying),
                triggers =
                    listOf(
                        link("had coins", met("coins >= 100")),
                        link("broke", met("coins < 100")),
                        link("gave", Var.Computed(gave)),
                    ),
            ),
            stepEntry("had coins"),
            stepEntry("broke"),
            stepEntry("gave"),
            catalog = giving,
            coins = coins,
            writes = pays,
        ) { if (it.event.entry.name == "first") it.complete(heard, amount.of(3)) } shouldContainExactlyInAnyOrder
            listOf("first", "broke", "gave")
    }

    test("a let that a link or an entry behind it reads makes the chain wait for the realm, and goes on from there") {
        val asked = CopyOnWriteArrayList<Set<String>>()
        val realm = keepingSevens(asked)
        val source = "let before = 7\nlet after = before\nlet unread = before"
        val changes = Var.Computed<Changes, InteractionContext>(formula(source))
        chain(
            stepEntry("first", changes = changes, triggers = listOf(link("second", reads("before")))),
            stepEntry("second", next = listOf("third")),
            stepEntry("third", condition = reads("after")),
            writes = realm,
        ) shouldContainExactly listOf("first", "second", "third")
        chain(stepEntry("first", changes = changes, next = listOf("second")), stepEntry("second"), writes = realm) shouldContainExactly
            listOf("first", "second")
        asked shouldContainExactly listOf(setOf("before", "after"), emptySet())
    }

    test("a let that is published while the action of its entry runs goes along to the links published with it") {
        val said = plainSource(Said::class)
        val asked = CopyOnWriteArrayList<Set<String>>()

        fun content(
            source: String,
            condition: Var<Boolean, InteractionContext>,
        ) = FormulaPublication(
            saidEntry("start", next = listOf("first")),
            stepEntry("first", changes = Var.Computed(formula(source)), triggers = listOf(link("second", condition))),
            stepEntry("second"),
        ).content()
        lateinit var publishes: () -> Unit
        val reached =
            StepsReached {
                if (it.event.entry.name == "first") publishes()
                it.complete()
            }
        EventHarness(said, Event_startHandler(), reached.handler, writes = keepingSevens(asked)).use { events ->
            publishes = { events.publish(content("let price = 7", reads("price"))) }
            events.publish(content("let unread = 7", Var.Value(true)))
            said.fire(Said(alex, "go"), originOf(alex))
            repeat(4) { events.tick() }
        }

        asked shouldContainExactly listOf(setOf("price"))
        reached.names shouldContainExactly listOf("first", "second")
    }

    test("two links to one entry are two ways there, each with its own condition") {
        val once = listOf(link("reward", met("coins > 0")), link("reward", met("coins == 0")))
        val twice = listOf(link("reward"), link("reward", met("coins == 0")))

        chain(stepEntry("first", triggers = once), stepEntry("reward")) shouldContainExactly listOf("first", "reward")
        chain(stepEntry("first", triggers = twice), stepEntry("reward")) shouldContainExactly listOf("first", "reward", "reward")
    }

    test("an entry reads what the link it came by filled in, and so does every entry behind it") {
        val heard = CopyOnWriteArrayList<Pair<String, Any?>>()
        val asks = mapOf("amount" to int)
        val more = formula("amount > 5").reading("amount", producer = "reward", output = inputId(0))

        chain(
            stepEntry("first", next = listOf("reward", "reward")).fillingIn(0, int, "5").fillingIn(1, int, "coins * 2"),
            stepEntry("reward", inputs = asks, triggers = listOf(link("behind"), link("rich", Var.Computed(more)))),
            stepEntry("behind"),
            stepEntry("rich", condition = Var.Computed(more)),
            coins = AtomicInteger(10),
        ) { step ->
            heard += step.event.entry.name to step.context.filled[producer("reward")]?.get(inputId(0))
            step.complete()
        }

        heard shouldContainExactlyInAnyOrder
            listOf("first" to null, "reward" to 5, "reward" to 20, "behind" to 5, "behind" to 20, "rich" to 20)
    }

    test("a link without a value its entry needs is not followed, and the links beside it are") {
        chain(
            stepEntry("first", next = listOf("empty", "unreadable", "optional", "filled"))
                .fillingIn(1, int, "nothing")
                .fillingIn(3, int, "1"),
            stepEntry("empty", inputs = mapOf("amount" to int)),
            stepEntry("unreadable", inputs = mapOf("amount" to int)),
            stepEntry("optional", inputs = mapOf("amount" to int.nullable())),
            stepEntry("filled", inputs = mapOf("amount" to int)),
        ) shouldContainExactlyInAnyOrder listOf("first", "optional", "filled")
    }

    test("a value a link still fills in for an input its entry no longer has is passed over") {
        chain(
            stepEntry("first", next = listOf("renovated")).fillingIn(0, int to "1", int to "nothing"),
            stepEntry("renovated", inputs = mapOf("amount" to int)),
        ) shouldContainExactly listOf("first", "renovated")
    }

    test("an entry whose link fills in no protagonist runs for nobody, never for the player before it") {
        val said = plainSource(Said::class)
        val reached = StepsReached { it.complete() }
        val anyone = mapOf("protagonist" to ProtagonistDefinition.id.use().nullable())
        EventHarness(said, Event_startHandler(), reached.handler).use { events ->
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("first")),
                    stepEntry("first", next = listOf("given nobody", "asks nobody")).fillingIn(0, anyone.values.single(), "null"),
                    stepEntry("given nobody", inputs = anyone, next = listOf("behind")),
                    stepEntry("behind"),
                    stepEntry("asks nobody"),
                ).content(),
            )
            said.fire(Said(alex, "go"), originOf(alex))
            repeat(4) { events.tick() }
        }

        reached.runs shouldContainExactlyInAnyOrder
            listOf("first" to alex, "given nobody" to null, "behind" to null, "asks nobody" to alex)
    }

    test("an entry whose condition is not met does nothing, and nothing behind it runs") {
        val writes = RefusedWrites("The purse is empty")

        chain(
            stepEntry("first", next = listOf("closed", "open")),
            stepEntry("closed", next = listOf("behind"), condition = Var.Value(false), changes = Var.Value(paying)),
            stepEntry("behind"),
            stepEntry("open"),
            writes = writes,
        ) shouldContainExactly listOf("first", "open")
        writes.asked shouldBe 0
    }

    test("a condition that cannot be read closes only its own way") {
        chain(
            stepEntry("first", triggers = listOf(link("behind link", met("nothing")), link("failing"), link("open"))),
            stepEntry("behind link"),
            stepEntry("failing", condition = met("nothing")),
            stepEntry("open"),
        ) shouldContainExactly listOf("first", "open")
    }

    test("a step that goes on for each of some players changes once, and gives each way its player and chances of their own") {
        val said = plainSource(Said::class)
        val seeds = CopyOnWriteArrayList<Triple<String, Identity?, String?>>()
        val found = CopyOnWriteArrayList<Identity?>()
        val writes = CountedWrites()
        val reached =
            StepsReached { step ->
                seeds += Triple(step.event.entry.name, step.subject, step.context.get(ChainSeed::class)?.chain)
                if (step.event.entry.name != "each") {
                    found += step.context.output(producer("each"), protagonistOutput)
                    return@StepsReached
                }
                step.completeForEach(listOf(steve, alex, steve))
            }
        EventHarness(said, Event_startHandler(), reached.handler, held = setOf(alex, steve), writes = writes).use { events ->
            val isSteve = formula("protagonist.principal.id == \"steve\"").reading("protagonist", producer = "each", output = "protagonist")
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("each")),
                    stepEntry("each", triggers = listOf(link("all"), link("steve", Var.Computed(isSteve))), changes = Var.Value(paying)),
                    stepEntry("all"),
                    stepEntry("steve"),
                    catalog = FixtureCatalog(dynamics = listOf(ForEachPlayer)),
                ).content(),
            )
            said.fire(Said(alex, "go"), originOf(alex))
            repeat(3) { events.tick() }
        }

        reached.runs shouldContainExactlyInAnyOrder listOf("each" to alex, "all" to alex, "all" to steve, "steve" to steve)
        found shouldContainExactlyInAnyOrder listOf(alex, steve, steve)
        writes.asked shouldBe 1
        // What one player rolled stays the same along the chain, and the other one rolls for themselves.
        seeds
            .filter { it.second == alex }
            .map { it.third }
            .distinct()
            .size shouldBe 1
        seeds
            .filter { it.first == "all" }
            .map { it.third }
            .distinct()
            .size shouldBe 2
    }

    test("a step that chooses is offered only its links whose condition is met, and goes on through those it takes") {
        val offered = CopyOnWriteArrayList<String>()

        chain(
            stepEntry("first", triggers = listOf(link("closed", Var.Value(false)), link("passed over"), link("chosen"))),
            stepEntry("closed"),
            stepEntry("passed over"),
            stepEntry("chosen"),
        ) { step ->
            step.complete(step.triggers()) { possible ->
                possible
                    .also {
                        offered +=
                            it.map { link ->
                                link.to().target.value
                            }
                    }.takeLast(1)
            }
        } shouldContainExactly listOf("first", "chosen")
        offered shouldContainExactly listOf("passed over", "chosen")
    }

    test("a step that chooses a link it was not offered fails and starts none of its links") {
        chain(
            stepEntry("first", triggers = listOf(link("closed", Var.Value(false)), link("open"))),
            stepEntry("closed"),
            stepEntry("open"),
        ) { step -> step.complete(step.triggers()) { step.triggers() } } shouldContainExactly listOf("first")
    }

    test("a step that goes on through links of another entry fails before it makes changes") {
        val writes = RefusedWrites("The purse is empty")
        val others = CopyOnWriteArrayList<RecordScope<Link>>()

        chain(
            stepEntry("first", next = listOf("second")),
            stepEntry("second", next = listOf("third"), changes = Var.Value(paying)),
            stepEntry("third"),
            writes = writes,
        ) { step ->
            if (others.isEmpty()) step.complete().also { others += step.triggers() } else step.complete(others) { it }
        } shouldContainExactly listOf("first", "second")
        writes.asked shouldBe 0
    }

    test("a step never runs as an event of its own, which would bring nothing along") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        val refused = CopyOnWriteArrayList<Boolean>()
        val entry = stepEntry("reward")
        EventHarness(
            said,
            after(Said::class) { event, _ ->
                val step = TriggeredEvent(ResourceIdentity(ResourceId("reward")), entry.value as StepEntry, event.protagonist)
                refused += runCatching { emit(step) }.isFailure
            },
            reached.handler,
        ).use { events ->
            events.publish(FormulaPublication(entry).content())

            said.fire(Said(alex, "hello"), originOf(alex))
            repeat(2) { events.tick() }

            refused shouldContainExactly listOf(true)
            reached.names shouldBe emptyList()
        }
    }

    test("a chain about nobody runs its steps once, and none of the actions that need a player") {
        val restock =
            VariableEventEntry<Unit, Int>(
                Ref(ResourceId("sequence")),
                "empty",
                GraphPlacement(),
                Ref(ResourceId("stock")),
                triggers = links(listOf("restock")),
            )
        val changed = TestSource(VariableChanged::class, VariableEventEntry::class)
        val greeted = CopyOnWriteArrayList<String>()
        val reached = StepsReached { it.complete() }
        EventHarness(
            changed,
            VariableChangedVariableEventEntry_startHandler(),
            reached.handler,
            after(TriggeredEvent::class, Param.Triggered(StepEntry::class.ruleType()), Param.Value("chat", typeOf<HasChat>())) { event, _ ->
                greeted += event.entry.name
            },
            LivePlayers(alex, steve),
            held = setOf(alex, steve),
        ).use { events ->
            events.publish(
                FormulaPublication(
                    PublishedResource("empty", VariableEventEntryDefinition.id.use(listOf(ScalarKind.UNIT.use, int)), restock),
                    stepEntry("restock", next = listOf("announce")),
                    stepEntry("announce"),
                ).content(),
            )

            changed.fire(VariableChanged(restock, ResourceIdentity<Entry>(ResourceId("empty")), protagonist = null))
            repeat(3) { events.tick() }

            reached.runs shouldContainExactly listOf("restock" to null, "announce" to null)
            greeted shouldBe emptyList()
        }
    }

    test("equal starts of an event are one only when one player caused each, and all that follows from one runs") {
        val said = plainSource(Said::class)
        val reached = StepsReached { it.complete() }
        EventHarness(said, Event_startHandler(), reached.handler, held = setOf(alex, steve, protagonist("sam"))).use { events ->
            val type = ProtagonistDefinition.id.use()
            val signature = FunctionTypeTemplate(context = emptyList(), parameters = emptyList(), result = type.toTemplate())
            val sam = liveReader("sam", signature) { fromKotlin(protagonist("sam"), signature.result) }
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("gift")).fillingIn(0, type, "sam()"),
                    stepEntry("gift", inputs = mapOf("protagonist" to type), next = listOf("left", "right")),
                    stepEntry("left", next = listOf("thanks")),
                    stepEntry("right", next = listOf("thanks")),
                    stepEntry("thanks"),
                ).content(EngineFormulas(fixtureFormulas.functions + ("sam" to listOf(sam)), fixtureFormulas.typeNames)),
            )

            val happenings =
                listOf(
                    listOf(alex to originOf(alex), alex to originOf(alex)) to 1,
                    listOf(alex to originOf(alex), steve to originOf(steve)) to 2,
                    listOf(alex to null, alex to null) to 2,
                )
            for ((happening, times) in happenings) {
                reached.names.clear()
                happening.forEach { (player, origin) -> said.fire(Said(player, "hello"), origin) }
                repeat(5) { events.tick() }

                val once = listOf("gift", "left", "right", "thanks", "thanks")
                reached.names shouldContainExactlyInAnyOrder List(times) { once }.flatten()
            }
        }
    }

    test("equal events a rule raises each start the entries behind them, also when one player caused what it raises them for") {
        val poked = plainSource(Poke::class)
        val reached = StepsReached { it.complete() }
        val sam = protagonist("sam")
        EventHarness(
            poked,
            after(Poke::class) { poke, _ -> repeat(poke.strength) { emit(Said(sam, "ouch")) } },
            Event_startHandler(),
            reached.handler,
            held = setOf(alex, steve, sam),
        ).use { events ->
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("gift")),
                    stepEntry("gift", next = listOf("thanks")),
                    stepEntry("thanks"),
                ).content(),
            )

            for ((pokes, times) in listOf(listOf(Poke(alex, strength = 8)) to 8, listOf(Poke(alex), Poke(alex)) to 2)) {
                reached.names.clear()
                pokes.forEach { poked.fire(it, originOf(it.protagonist)) }
                repeat(4) { events.tick() }

                reached.names shouldContainExactlyInAnyOrder listOf("gift", "thanks").flatMap { name -> List(times) { name } }
            }
        }
    }

    test("going one way three times in one call starts its entry three times") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(said, Event_startHandler(), reached.handler).use { events ->
            events.publish(FormulaPublication(saidEntry("start", next = List(3) { "reward" }), stepEntry("reward")).content())

            said.fire(Said(alex, "hello"), originOf(alex))
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("reward", "reward", "reward")
        }
    }

    test("a step fires the links stored in the publication applied now") {
        val said = plainSource(Said::class)
        val reached = StepsReached { step -> step.complete() }
        EventHarness(
            said,
            Event_startHandler(),
            reached.handler,
        ).use { events ->
            events.publish(FormulaPublication(saidEntry("start", next = listOf("old step")), stepEntry("old step")).content())
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("new step")),
                    stepEntry("new step", next = listOf("end")),
                    stepEntry("end"),
                ).content(),
            )

            said.fire(Said(alex, "hello"), originOf(alex))
            events.tick()
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("new step", "end")
        }
    }

    test("a start whose entry the publication applied when it runs no longer holds is dropped, never run against the old one") {
        val said = plainSource(Said::class)
        val reached = StepsReached { step -> step.complete() }
        EventHarness(
            said,
            Event_startHandler(),
            reached.handler,
        ).use { events ->
            events.publish(
                FormulaPublication(saidEntry("start", next = listOf("removed step")), stepEntry("removed step")).content(),
            )

            said.fire(Said(alex, "hello"), originOf(alex))
            // The start runs and fires its link; the linked start waits for the next tick end.
            events.tick()
            events.publish(FormulaPublication(saidEntry("start")).content())
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf()
        }
    }
}

/** Has the steps of these tests always give what they heard, and lets them leave out the amount they give on either kind of link, and the note they give when they went well. */
private object StepOutputs : DynamicProvider {
    override fun Dynamics.register() {
        listOf(StepEntryFields.triggers, StepEntryFields.refused).forEach { links -> produces(links) { field("heard", text) } }
        produces(StepEntryFields.triggers) {
            field("amount", int.nullable())
            field("note", text.nullable())
        }
        produces(StepEntryFields.refused) { field("amount", int.nullable()) }
    }
}

/** Whether the let [name] that the entry `first` kept is seven, as [keepingSevens] keeps it. */
private fun reads(name: String) =
    Var.Computed<Boolean, InteractionContext>(formula("$name == 7").reading(name, producer = "first", output = name))

/** A realm that makes every change and gives back seven for each let it is asked to keep, which it adds to [asked]. */
private fun keepingSevens(asked: MutableList<Set<String>>) =
    object : Submissions {
        override suspend fun submit(write: Write): Attempt {
            val keeps = (write as Changes).keeps.also { asked += it }
            if (keeps.isEmpty()) return Committed
            return Kept(keeps.associateWith { PortableValue(actualType = int, payload = DataValue.integer(7L)) })
        }

        override suspend fun submit(write: GuardedWrite): Decision = error("Nothing here is guarded.")
    }

/** The formula function `coins`, which gives what the purse [coins] holds when it is asked. */
private fun purse(coins: AtomicInteger): FormulaFunction {
    val signature = FunctionTypeTemplate(context = emptyList(), parameters = emptyList(), result = int.toTemplate())
    return liveReader("coins", signature) { fromKotlin(coins.get(), signature.result) }
}

/** Has the links of the steps of a test give a player, as those of an entry that goes on for each of a list do. */
private object ForEachPlayer : DynamicProvider {
    override fun Dynamics.register() {
        runsForPlayer(StepEntryFields.triggers)
        afterChanges(StepEntryFields.triggers)
    }
}

/** Stands in for the engine's stored data, which needs a realm: it makes every write and counts them. */
private class CountedWrites : Submissions {
    var asked = 0
        private set

    override suspend fun submit(write: Write): Attempt = Committed.also { asked++ }

    override suspend fun submit(write: GuardedWrite): Decision = error("Nothing here is guarded.")
}

/** Stands in for the engine's stored data, which needs a realm: it refuses every write with [message]. */
private class RefusedWrites(
    private val message: String,
) : Submissions {
    var asked = 0
        private set

    override suspend fun submit(write: Write): Attempt = Refused(message).also { asked++ }

    override suspend fun submit(write: GuardedWrite): Decision = Refused(message).also { asked++ }
}
