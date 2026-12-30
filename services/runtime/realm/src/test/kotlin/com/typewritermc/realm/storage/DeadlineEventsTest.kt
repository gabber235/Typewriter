package com.typewritermc.realm.storage

import com.typewritermc.authoring.field
import com.typewritermc.engine.events.EventEntryFields
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.deadline
import com.typewritermc.engine.events.deadlineEventEntry
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.overrides.during
import com.typewritermc.engine.overrides.name
import com.typewritermc.engine.overrides.overrideEntry
import com.typewritermc.engine.overrides.result
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.requirements
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.events.DeadlineSubscriberFields
import com.typewritermc.events.StoredVariable
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.toldOf
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.BookImport
import com.typewritermc.library.BookSetup
import com.typewritermc.library.Imports
import com.typewritermc.library.book
import com.typewritermc.library.condition
import com.typewritermc.library.imports
import com.typewritermc.library.library
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.FormulaPageBuilder
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.computed
import com.typewritermc.realm.testing.declares
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.fieldKey
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.plain
import com.typewritermc.realm.testing.publishToEngine
import com.typewritermc.realm.testing.setVar
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.KeepServerOn
import com.typewritermc.stored.OverrideInForce
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.ServerRun
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.TellOverrides
import com.typewritermc.stored.ToldOverrides
import com.typewritermc.stored.ToldValue
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteRun
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningDefinition
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.time.DateDefinition
import com.typewritermc.types.FORMULA_USE
import com.typewritermc.types.Ref
import com.typewritermc.types.functionUse
import com.typewritermc.types.nullable
import com.typewritermc.types.timestamp
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.longs.shouldBeGreaterThan
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.time.Clock
import kotlin.time.Duration
import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant
import kotlin.time.TestTimeSource
import kotlin.time.toKotlinInstant
import com.typewritermc.types.ResourceId as AuthorResourceId

private val SMITHS_CUSTOMER = Protagonist(PrincipalId("minecraft", "customer"))
private const val WHILE_FORGING = "if (value.stage == Forging) value.end else null"
private const val FINISH = "order = Order(order.start, order.end, Ready)\nracks += 1"

/** An event that waits for the [deadline] a value of [variable] says. */
private class Waiting(
    val variable: String,
    val deadline: String,
    val changes: String,
)

private val OPENING = mapOf("opening" to Waiting("fair", "value", "racks += 1"))
private val FINISHED = Waiting("order", WHILE_FORGING, FINISH)

/** The published smithy, and what each of its parts is called there. */
private class Smithy(
    val published: ExecutionValues,
    val named: Map<String, ResourceId>,
) {
    /** This publication without the entry [name]. */
    fun without(name: String) =
        ExecutionValues(
            published.records - named.getValue(name),
            published.exports,
            published.catalog,
            published.bindings,
            published.functions,
            published.typeNames,
            published.typeExtensions,
            outputs = published.outputs,
        )
}

/** A realm that keeps a customer's order and finishes it, while no engine runs. */
private class ForgingRealm(
    private val smithy: Smithy,
    private val lease: RealmCatalogLease,
    val store: StoredRepository,
    val time: TestTimeSource,
    private val clock: Clock,
    private val published: (String?) -> ExecutionValues,
) : AutoCloseable {
    private var writes = 0L
    private val codec = StoredCodec(smithy.published.catalog, smithy.published.bindings)
    val owner = codec.encode(SMITHS_CUSTOMER).ownerKey()
    val lobby = codec.encode(LOBBY.engine).ownerKey()
    private var runtime = start()

    private fun start() =
        StoredRuleRuntime(store, lease, published = { id, _ -> published(id) }, clock = clock)
            .also { it.install(checkNotNull(store.publication())) }

    fun restart() {
        runtime.close()
        runtime = start()
    }

    /** Publishes [publication], as a creator does while the realm runs. */
    fun publish(publication: String) {
        store.publication(publication)
        runtime.install(publication)
    }

    /** The realm's view of who can write here: the customer and the server `lobby`. */
    private fun view() =
        store.view(checkNotNull(store.publication()), listOf(owner, lobby).associateWith { checkNotNull(store.lifetime(it)) })

    /** What the changes of the event entry [name] make of the customer's values now. */
    fun attempt(name: String): StoredView {
        val values = published(store.publication())
        val at = ValueLocation(resource = smithy.named.getValue(name), path = EventEntryFields.changes.path)
        val event = OutputName(at.resource.toResourceId(), "event").slot to FixtureHappening(SMITHS_CUSTOMER)
        return attempt(values.read(at, mapOf(event)) as Changes, name)
    }

    private fun attempt(
        write: Write,
        name: String,
    ): StoredView {
        val values = published(store.publication())
        val view = view()
        val active = StoredCodec(values.catalog, values.bindings)
        view.execute(active, active.encode(write), WriteRun("write:$name:${writes + 1}", clock.instant()), values)
        return view
    }

    /** One that must decide again keeps its number. */
    fun submit(view: StoredView): StoredCommit =
        store.commit(StoredSubmission("engine", writes + 1), view.result()).also { if (it is StoredCommit.Decided) writes++ }

    fun act(name: String): Attempt = (submit(attempt(name)) as StoredCommit.Decided).decision

    /** Has the server `lobby` tell that `fair` reads as the moment after [passed] because of an override, or as saved without one. */
    fun tellFair(passed: Duration?) {
        val moment = passed?.let { DataValue.timestamp(clock.instant().toKotlinInstant() + it) }
        val values =
            moment?.let {
                mapOf(
                    "" to
                        ToldValue(
                            DataValue.serializer.toJsonCode(it),
                            listOf(OverrideInForce(AuthorResourceId("override"), InstancePath())),
                        ),
                )
            }
        val fair = variableValue(ResourceIdentity<Variable<Unit, Any>>(smithy.named.getValue("fair").toResourceId()), Unit).place
        write(TellOverrides(LOBBY, listOf(ToldOverrides(checkNotNull(toldOf(fair)), listOf(LOBBY), values.orEmpty()))))
    }

    /** Lets [passed] go by while the server `lobby` stays on. */
    suspend fun whileOn(passed: Duration) =
        repeat((passed / KEPT_EVERY).toInt()) {
            after(KEPT_EVERY)
            write(KeepServerOn(LOBBY))
        }

    private fun write(write: Write) {
        submit(attempt(write, "server")) shouldBe StoredCommit.Decided(Committed)
    }

    suspend fun drain() = withTimeout(30_000) { while (runtime.step()) Unit }

    /** Lets [passed] go by. A deadline that leads to another is seen a second later, so this looks a few seconds longer. */
    suspend fun after(passed: Duration) {
        time += passed
        repeat(LOOKS) {
            drain()
            time += 1.seconds
        }
        time += (-LOOKS).seconds
    }

    fun held(name: String): Any? =
        stored(
            variableValue(ResourceIdentity<Variable<Protagonist, Any>>(smithy.named.getValue(name).toResourceId()), SMITHS_CUSTOMER).place,
        )

    /** The events whose links wait for a server. */
    fun waiting() = store.waiting(codec).map { it.event.toSkir() }

    fun shared(name: String): Any? =
        stored(variableValue(ResourceIdentity<Variable<Unit, Any>>(smithy.named.getValue(name).toResourceId()), Unit).place)

    /** The stage the order called [name] is in, or null when there never was one. */
    fun stage(name: String = "order"): String? = row(name)?.let { STAGE.find(it)?.value }

    private fun row(name: String): String? = store.get(addressOf(name))?.toString()

    /** What waits for the end of the customer's order. */
    fun jobs(): List<StoredDeadline> = store.deadlines(listOf(addressOf("order")))

    private fun addressOf(name: String): StoredAddress {
        val variable = ResourceIdentity<Variable<Protagonist, Any>>(smithy.named.getValue(name).toResourceId())
        return codec.wire(variableValue(variable, SMITHS_CUSTOMER).place).address()
    }

    private fun stored(place: com.typewritermc.stored.Place): Any? {
        val row = store.get(codec.wire(place).address()) ?: return null
        return smithy.published.decode(place.declaration as Declaration.Content, DataValue.serializer.fromJson(row))
    }

    val refusals: List<String> get() = store.refusals(10).map { it.reason }

    override fun close() = runtime.close()

    private companion object {
        const val LOOKS = 6
        val KEPT_EVERY = 20.seconds
        val LOBBY = ServerRun(Engine(EngineId("lobby")), "first")
        val STAGE = Regex("Idle|Forging|Ready")
    }
}

/** What a customer can do at the counter. `order` moves on by itself while it is forging. */
private val ACTS =
    mapOf(
        "earn" to "purse += 50",
        "start" to
            "require(order.stage == Idle, \"The forge is busy\")\n" +
            "if (freeToday(last_free, today)) { last_free = today } else { purse -= price }\n" +
            "order = Order(now, now + 10.minutes, Forging)",
        "claim" to
            "require(order.stage == Ready, \"Nothing is ready\")\nclaimed += 1\norder = Order(order.start, order.end, Idle)",
        "postpone" to "order = Order(order.start, order.end + 10.minutes, order.stage)",
        "polish" to "order = Order(order.start - 1.minutes, order.end, order.stage)",
        "cancel" to "order = Order(order.start, order.end, Idle)",
        "again" to "order = Order(order.start, order.end, Forging)",
        "repair" to "require(order.stage == Forging, \"Nothing is stuck\")\norder = Order(order.start, now + 1.minutes, Forging)",
        "tire" to "tired += 1",
        "announce" to "fair = now + 10.minutes",
    )

/** What [variable] is kept for. */
private fun keyOf(variable: String): TypeUse =
    if (variable in setOf("racks", "fair")) ScalarKind.UNIT.use else ProtagonistDefinition.id.use()

private suspend fun smithy(
    name: String,
    events: Map<String, Waiting> = mapOf("finished" to FINISHED),
    follows: Map<String, Pair<String, String>> = emptyMap(),
    book: BookSetup.(Map<String, ResourceId>) -> Unit = {},
    body: suspend RealmFixture.(Smithy) -> Unit,
) {
    val named = linkedMapOf<String, ResourceId>()
    val page =
        setup(name) {
            library {
                books.book("camp") {
                    pages.staticPage("rest") {
                        named["tired"] =
                            elements
                                .variable<Protagonist, Int>("tired", ProtagonistDefinition.id.use(), intUse) {
                                    keys(perPlayer)
                                    this.name("tired")
                                    holds(oneValue(intUse, Var.Value(0)))
                                }.id
                                .toSkir()
                    }
                }
                val camp = books.idOf("camp")
                books.book("smithy") {
                    imports(Imports(books = listOf(BookImport(Ref(camp)))))
                    book(named)
                    val variables = linkedMapOf<String, SetupHandle<StoredVariable>>()
                    pages.staticPage("stock") {
                        val date = DateDefinition.id.use()
                        val order =
                            with(FormulaPageBuilder(elements, named)) {
                                definition("price", intUse, 30)
                                definition("room", intUse, 5)
                                definition("grace", ScalarKind.DURATION.use, Duration.ZERO)
                                definition("epoch", ScalarKind.TIMESTAMP.use, Instant.fromEpochSeconds(0))
                                formula(
                                    "freeToday",
                                    functionUse(
                                        parameters = listOf("last" to date.nullable(), "date" to date),
                                        result = ScalarKind.BOOLEAN.use,
                                    ),
                                    "last == null || (last ?: date) < date",
                                )
                                val stage =
                                    customType(
                                        "Stage",
                                        declares {
                                            union {
                                                case("Idle")
                                                case("Forging")
                                                case("Ready")
                                            }
                                        },
                                    )
                                customType("Order") {
                                    field("start", ScalarKind.TIMESTAMP.use)
                                    field("end", ScalarKind.TIMESTAMP.use)
                                    field("stage", fieldKey(stage))
                                }
                            }

                        fun number(
                            key: String,
                            rules: List<Requirement<Int>> = emptyList(),
                        ) {
                            variables[key] =
                                elements.variable<Protagonist, Int>(key, ProtagonistDefinition.id.use(), intUse) {
                                    keys(perPlayer)
                                    this.name(key)
                                    holds(oneValue(intUse, Var.Value(0)))
                                    requirements(rules)
                                }
                        }

                        fun orders(key: String) {
                            variables[key] =
                                elements.variable<Protagonist, Any>(key, ProtagonistDefinition.id.use(), fieldKey(order)) {
                                    keys(perPlayer)
                                    this.name(key)
                                    holds(oneValue(fieldKey(order), computed("Order(epoch, epoch, Idle)")))
                                }
                        }
                        number("purse", listOf(Requirement(Var.Computed(Formula("value >= 0")), Var.Value("Insufficient funds"))))
                        number("claimed")
                        number("bell")
                        orders("order")
                        orders("delivery")
                        variables["last_free"] =
                            elements.variable<Protagonist, Any?>("last_free", ProtagonistDefinition.id.use(), date.nullable()) {
                                keys(perPlayer)
                                this.name("last_free")
                                holds(oneValue(date.nullable(), Var.Value(null)))
                            }
                        variables["racks"] =
                            elements.variable<Unit, Int>("racks", ScalarKind.UNIT.use, intUse) {
                                this.name("racks")
                                holds(oneValue(intUse, Var.Value(0)))
                                requirements(listOf(Requirement(Var.Computed(Formula("value <= room")), Var.Value("The racks are full"))))
                            }
                        variables["fair"] =
                            elements.variable<Unit, Instant>("fair", ScalarKind.UNIT.use, ScalarKind.TIMESTAMP.use) {
                                this.name("fair")
                                holds(oneValue(ScalarKind.TIMESTAMP.use, Var.Value(Instant.fromEpochSeconds(0))))
                            }
                        variables.forEach { (key, variable) -> named[key] = variable.id.toSkir() }
                    }
                    val held: Map<String, TypeUse> =
                        mapOf(
                            "order" to fieldKey(named.getValue("Order")),
                            "delivery" to fieldKey(named.getValue("Order")),
                            "fair" to ScalarKind.TIMESTAMP.use,
                        )
                    pages.manifestPage("overrides") {
                        elements.overrideEntry<Instant>("postponed", ScalarKind.TIMESTAMP.use) {
                            this.name("postponed")
                            variable = variables.getValue("fair")
                            during(Var.Value(true))
                            result(Var.Computed(Formula("value + 1.days")))
                        }
                    }
                    // The one name from another book.
                    val elsewhere = named.filterKeys { it == "tired" }
                    pages.sequencePage("counter") {
                        for ((act, source) in ACTS) {
                            named[act] =
                                elements
                                    .eventEntry<FixtureHappening>(act, FixtureHappeningDefinition.id.use()) {
                                        this.name(act)
                                        changes(Var.Computed(boundFormula(source, elsewhere)))
                                    }.id
                                    .toSkir()
                        }
                        for ((key, event) in events) {
                            named[key] =
                                elements
                                    .deadlineEventEntry<Any, Any>(key, keyOf(event.variable), held.getValue(event.variable)) {
                                        this.name(key)
                                        variable = variables.getValue(event.variable)
                                        deadline(Var.Computed(Formula(event.deadline)))
                                        changes(Var.Computed(Formula(event.changes)))
                                    }.id
                                    .toSkir()
                        }
                        for ((key, event) in follows) {
                            elements.variableEventEntry<Any, Any>(key, keyOf(event.first), held[event.first] ?: intUse) {
                                this.name(key)
                                variable = variables.getValue(event.first)
                                changes(Var.Computed(Formula(event.second)))
                            }
                        }
                    }
                }
            }
        }
    withSetup(page, catalog = routeFixtureCatalog) {
        settle()
        // Nothing with an error can be published, so a mistake in this smithy must not look like a deadline that failed.
        named.mapValues { (_, id) -> errorsOn(id).map { it.message } }.filterValues { it.isNotEmpty() } shouldBe emptyMap()
        body(Smithy(publishToEngine().execution, named))
    }
}

/** Runs [body] on a realm whose publication "first" is [first], and whose every later one is [later]. */
private suspend fun Smithy.onRealm(
    first: ExecutionValues = published,
    later: ExecutionValues = published,
    body: suspend ForgingRealm.() -> Unit,
) {
    val active = routeFixtureCatalog.activate("deadline-events")
    active.owner.use {
        active.lease.use { lease ->
            val time = TestTimeSource()
            val clock = time.storedClock()
            storedDatabase("first", clock = clock) { store ->
                ForgingRealm(this, lease as RealmCatalogLease, store, time, clock) { if (it == "first") first else later }.use { realm ->
                    store.admit(realm.owner)
                    store.admit(realm.lobby)
                    realm.drain()
                    realm.body()
                }
            }
        }
    }
}

/** Changes what the event [entry] waits for to [source]. */
private fun RealmFixture.setDeadline(
    entry: ResourceId,
    source: String,
): EditIntent =
    EditIntent.createSetValue(
        at = ValueLocation(resource = entry, path = DeadlineSubscriberFields.deadline.path.field("formula")),
        value = encoder.encode(FORMULA_USE.use, Formula(source)),
    )

/** What the realm makes of a value that says when something must happen, with no engine there to see it. */
val DeadlineEventsTest by testSuite {
    test("a paid order finishes while the realm is down, waits for its customer, and is handed out to one of two claims") {
        smithy("order") { smithy ->
            smithy.onRealm {
                act("earn") shouldBe Committed
                act("start") shouldBe Committed
                held("purse") shouldBe 50
                act("start") shouldBe Refused("The forge is busy")
                after(10.minutes)
                act("claim") shouldBe Committed

                // The free order of today is gone, so this one is paid.
                act("start") shouldBe Committed
                held("purse") shouldBe 20
                after(9.minutes)
                stage() shouldBe "Forging"
                act("claim") shouldBe Refused("Nothing is ready")

                time += 1.days
                restart()
                after(0.seconds)
                stage() shouldBe "Ready"
                shared("racks") shouldBe 2

                val (here, there) = attempt("claim") to attempt("claim")
                submit(here) shouldBe StoredCommit.Decided(Committed)
                // The other claim read an order that is gone by now, so it decides again.
                submit(there) shouldBe StoredCommit.Retry
                act("claim") shouldBe Refused("Nothing is ready")
                held("claimed") shouldBe 2
                stage() shouldBe "Idle"

                // Another day, another free order.
                act("start") shouldBe Committed
                held("purse") shouldBe 20
                refusals.shouldBeEmpty()
            }
        }
    }

    test("an order the purse cannot cover charges nothing and leaves nothing to finish") {
        smithy("poor") { smithy ->
            smithy.onRealm {
                act("start") shouldBe Committed
                after(10.minutes)
                act("claim") shouldBe Committed
                val before = held("order")

                act("start") shouldBe Refused("Insufficient funds")
                held("purse") shouldBe null
                held("order") shouldBe before
                after(1.days)
                shared("racks") shouldBe 1
                stage() shouldBe "Idle"
            }
        }
    }

    test("a refused finish keeps the order and its reason, and finishes for the same price once it is set again") {
        smithy("full") { smithy ->
            commit(setVar(smithy.named.getValue("room"), intUse, plain(0))).shouldBeCommitted()
            settle()
            val full = publishToEngine().execution
            smithy.onRealm(first = full) {
                act("earn")
                act("start")
                act("cancel")
                act("start")
                held("purse") shouldBe 20
                after(10.minutes)
                stage() shouldBe "Forging"
                refusals shouldBe listOf("The racks are full")

                // More room does not bring back a finish that was refused.
                publish("second")
                after(1.days)
                stage() shouldBe "Forging"
                shared("racks") shouldBe null

                act("repair") shouldBe Committed
                refusals.shouldBeEmpty()
                after(1.minutes)
                stage() shouldBe "Ready"
                shared("racks") shouldBe 1
                held("purse") shouldBe 20
            }
        }
    }

    test("a later end postpones the order, taking it away cancels it, and any other change leaves it as it was") {
        smithy("moved") { smithy ->
            smithy.onRealm {
                act("start")
                act("postpone")
                after(15.minutes)
                stage() shouldBe "Forging"
                act("polish")
                after(5.minutes)
                stage() shouldBe "Ready"

                // The same end again is another deadline, and one that has passed is handled at once.
                act("again")
                after(0.seconds)
                stage() shouldBe "Ready"
                shared("racks") shouldBe 2

                act("claim")
                act("start") shouldBe Refused("Insufficient funds")
                act("again")
                act("cancel")
                after(1.days)
                stage() shouldBe "Idle"
                shared("racks") shouldBe 2
            }
        }
    }

    test("a deadline that stays in the value ends once, whatever else changes and however often the realm starts") {
        smithy("kept", events = mapOf("over" to Waiting("order", "value.end", "racks += 1"))) { smithy ->
            smithy.onRealm {
                act("start")
                after(10.minutes)
                shared("racks") shouldBe 1
                act("polish")
                restart()
                after(1.days)
                shared("racks") shouldBe 1
            }
        }
    }

    test("a value whose deadline cannot be computed is not stored") {
        smithy(
            "broken",
            events =
                mapOf(
                    "finished" to Waiting("order", "value.end + 1.minutes / ((value.end - value.start) / 20.minutes - 1.0)", FINISH),
                ),
        ) { smithy ->
            smithy.onRealm {
                act("start") shouldBe Committed
                val before = held("order")
                (act("postpone") as Refused).message shouldBe "The deadline of finished could not be read: DivisionByZero"
                held("order") shouldBe before
            }
        }
    }

    test("a finished order can start again for later, but not for a time that has passed") {
        fun again(end: String) = mapOf("finished" to Waiting("order", WHILE_FORGING, "racks += 1\norder = Order(order.end, $end, Forging)"))
        smithy("later", events = again("now + 10.minutes")) { smithy ->
            smithy.onRealm {
                act("start")
                after(15.minutes)
                after(10.minutes)
                shared("racks") shouldBe 2
            }
        }
        smithy("backwards", events = again("order.end + 1.minutes")) { smithy ->
            smithy.onRealm {
                act("start")
                after(15.minutes)
                shared("racks") shouldBe null
                refusals shouldBe listOf("A deadline that passed cannot be set again to a time that has passed")
            }
        }
    }

    test("events that start each other go on while each waits for its time, and are stopped once they start each other at once") {
        fun turn(
            from: String,
            to: String,
        ) = Waiting(
            "order",
            "if (value.stage == $from) value.end else null",
            "racks += 1\norder = Order(order.end, now + 10.minutes, $to)",
        )
        smithy("turns", events = mapOf("dusk" to turn("Forging", "Ready"), "dawn" to turn("Ready", "Forging"))) { smithy ->
            smithy.onRealm {
                act("start")
                repeat(3) { after(10.minutes) }
                shared("racks") shouldBe 3
                // Nobody looked for three turns, and one makes up for them all.
                after(35.minutes)
                shared("racks") shouldBe 4
                after(10.minutes)
                shared("racks") shouldBe 5
                refusals.shouldBeEmpty()
            }
        }
        smithy(
            "circle",
            events =
                mapOf(
                    "finished" to
                        Waiting(
                            "order",
                            WHILE_FORGING,
                            "order = Order(order.start, order.end, Ready)\ndelivery = Order(now, now, Forging)",
                        ),
                    "delivered" to
                        Waiting("delivery", WHILE_FORGING, "delivery = Order(delivery.start, now, Ready)\nbell += 1"),
                ),
            follows = mapOf("rung" to ("bell" to "order = Order(order.start, now, Forging)")),
        ) { smithy ->
            smithy.onRealm {
                act("start")
                after(10.minutes)
                stage() shouldBe "Ready"
                stage("delivery") shouldBe "Ready"
                held("bell") shouldBe 1
                refusals shouldBe listOf("This would start a deadline that led to it again at once, without end")
            }
        }
    }

    test("publishing an event finishes what was already overdue, and leaves what it would finish later to its time") {
        smithy("added") { smithy ->
            smithy.onRealm(first = smithy.without("finished")) {
                act("start")
                after(5.minutes)
                publish("second")
                after(0.seconds)
                stage() shouldBe "Forging"
                after(5.minutes)
                stage() shouldBe "Ready"
            }
            smithy.onRealm(first = smithy.without("finished")) {
                act("start")
                after(1.days)
                stage() shouldBe "Forging"
                publish("second")
                after(0.seconds)
                stage() shouldBe "Ready"
            }
        }
    }

    test("an order waits for what the published event says now, and finishes at most once") {
        smithy("edited", events = mapOf("finished" to Waiting("order", "value.end", "racks += 1"))) { smithy ->
            val event = smithy.named.getValue("finished")
            commit(setDeadline(event, "value.end + 5.minutes")).shouldBeCommitted()
            settle()
            val slower = publishToEngine().execution
            smithy.onRealm(later = slower) {
                act("start")
                after(8.minutes)
                store.publication("second")
                // Its time by the old event passes before anyone looked at the stored orders again.
                after(3.minutes)
                shared("racks") shouldBe null
                after(4.minutes)
                shared("racks") shouldBe 1
            }
            smithy.onRealm(later = slower) {
                act("start")
                store.publication("second")
                // Its time by the old event and by the new one have both passed.
                after(20.minutes)
                shared("racks") shouldBe 1
                refusals.shouldBeEmpty()
            }
            smithy.onRealm(first = slower, later = slower) {
                act("start")
                after(15.minutes)
                publish("second")
                after(1.days)
                shared("racks") shouldBe 1
            }
        }
    }

    test("an order waits for what a definition its deadline reads says now, and keeps its job when that says the same") {
        smithy("lenient", events = mapOf("finished" to Waiting("order", "value.end + grace", "racks += 1"))) { smithy ->
            commit(setVar(smithy.named.getValue("grace"), ScalarKind.DURATION.use, plain(5.minutes))).shouldBeCommitted()
            settle()
            val slower = publishToEngine().execution
            smithy.onRealm(later = slower) {
                act("start")
                publish("second")
                after(11.minutes)
                shared("racks") shouldBe null
                val waiting = jobs()
                publish("third")
                drain()
                jobs() shouldBe waiting
                after(4.minutes)
                shared("racks") shouldBe 1
            }
        }
    }

    test("an order that ends while its book is closed says so instead of being forgotten") {
        smithy("closed", book = { condition(Var.Computed(boundFormula("tired < 1", it))) }) { smithy ->
            smithy.onRealm {
                act("start")
                act("tire")
                after(10.minutes)
                stage() shouldBe "Forging"
                refusals shouldBe listOf("The book of finished did not apply when its deadline passed")
            }
        }
    }

    test("a player who joined after the last change is told that their order finished") {
        smithy("told") { smithy ->
            smithy.onRealm {
                act("start")
                drain()
                val joined = store.follow("engine", emptyList(), setOf(owner)).sequence
                coroutineScope {
                    val told = async(Dispatchers.Unconfined, CoroutineStart.UNDISPATCHED) { store.outcomes.first() }
                    after(10.minutes)
                    val outcome = withTimeout(10_000) { told.await() }
                    outcome.event.entry.resource.value shouldBe smithy.named.getValue("finished").value
                    outcome.event.owner shouldBe owner
                    outcome.event.given.keys shouldBe setOf("protagonist", "value")
                    outcome.refusal shouldBe null
                    outcome.change shouldBeGreaterThan joined
                }
                waiting().shouldBeEmpty()
            }
        }
    }

    test("an event waits for the moment an override says, and for the saved one again once that ends") {
        smithy("fair-override", events = OPENING) { smithy ->
            smithy.onRealm {
                act("announce")
                tellFair(5.minutes)
                whileOn(4.minutes)
                shared("racks") shouldBe null
                whileOn(1.minutes)
                shared("racks") shouldBe 1

                tellFair(null)
                whileOn(4.minutes)
                shared("racks") shouldBe 1
                whileOn(1.minutes)
                shared("racks") shouldBe 2
            }
        }
    }

    test("a moment that comes back after an override runs once, whether it passed before the override or during it") {
        smithy("fair-back", events = OPENING) { smithy ->
            for (passedBefore in listOf(true, false)) {
                smithy.onRealm {
                    act("announce")
                    if (passedBefore) after(10.minutes)
                    tellFair(1.days)
                    if (!passedBefore) whileOn(11.minutes)
                    shared("racks") shouldBe if (passedBefore) 1 else null

                    tellFair(null)
                    after(0.seconds)
                    shared("racks") shouldBe 1
                }
            }
        }
    }

    test("the saved moment counts again when the server that said another one is gone, even without saying so") {
        smithy("fair-gone", events = OPENING) { smithy ->
            smithy.onRealm {
                act("announce")
                tellFair(1.days)
                whileOn(9.minutes)
                shared("racks") shouldBe null
                after(2.minutes)
                shared("racks") shouldBe 1
            }
        }
    }

    test("the moment an override says counts again when its server is back after it was gone too long") {
        smithy("fair-returned", events = OPENING) { smithy ->
            smithy.onRealm {
                act("announce")
                tellFair(5.minutes)
                after(2.minutes)
                whileOn(4.minutes)
                shared("racks") shouldBe 1
            }
        }
    }

    test("a deadline everyone shares changes things once, and leaves its links waiting once for a server") {
        smithy("fair", events = OPENING) { smithy ->
            smithy.onRealm {
                act("announce")
                after(9.minutes)
                waiting().shouldBeEmpty()
                time += 1.days
                restart()
                after(0.seconds)
                restart()
                after(1.minutes)
                shared("racks") shouldBe 1
                waiting() shouldBe listOf(smithy.named.getValue("opening"))
            }
        }
    }
}
