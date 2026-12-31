package com.typewritermc.realm.storage

import com.typewritermc.engine.events.calendarEventEntry
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.deadline
import com.typewritermc.engine.events.deadlineEventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.schedule
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.requirements
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.extensions.basic.time.Cron
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.chain.chained
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.realm.authoring.AuthoringViewDelta
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.realm.publication.PublicationFixture
import com.typewritermc.realm.publication.PublicationResult
import com.typewritermc.realm.publication.all
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.StoredCodec
import com.typewritermc.testing.routes.FixtureContestedSecondGeneratedDynamicProvider
import com.typewritermc.testing.routes.FixtureRounds
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.time.Recurrence
import com.typewritermc.time.TimeZone
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.publication.EngineImplementationInputs
import skirout.editor.v1.publication.PublicationState
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.InputToken
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Duration
import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant
import kotlin.time.TestTimeSource
import java.time.Instant as JavaInstant

/** The fixtures beside Basic. Two of their providers contradict each other on purpose, which no realm could publish. */
private val MARKET_CATALOG =
    routeFixtureCatalog.copy(
        artifacts = routeFixtureCatalog.artifacts + RealmCatalog.extension("typewritermc:basic", Cron::class),
        without = setOf(FixtureContestedSecondGeneratedDynamicProvider::class),
    )

private const val ROTATE = "offer = random(1, 1_000_000)\nrotations += 1\nlast = scheduled"

/**
 * What the market of one publication does by itself: the event `rotate` makes [changes] on its [schedule], and the event
 * `sold_out` runs at what [soldOut] makes of the last moment.
 */
private enum class Market(
    val schedule: Recurrence?,
    val changes: String = ROTATE,
    val soldOut: String? = null,
) {
    CLOSED(null),
    SELLING(FixtureRounds(7.days), soldOut = "value + 30.days"),
    WEEKLY(FixtureRounds(7.days)),
    SUNDAY(Cron("0 9 * * SUN", TimeZone("Europe/Amsterdam")), "offer += 5\nrotations += 1\nlast = scheduled"),
    DOUBLED(FixtureRounds(7.days), "rotations += 2\nlast = scheduled"),
    DAILY(FixtureRounds(1.days)),
    FULL(FixtureRounds(7.days), "offer = 0\nrotations += 1000"),
}

/** A realm with a market that anyone can visit, though nobody does. */
private class MarketRealm(
    val fixture: PublicationFixture,
    private val lease: RealmCatalogLease,
    val time: TestTimeSource,
    private val named: Map<String, ResourceId>,
    private val books: Map<Market, Map<ResourceId, AuthoringRecord>>,
) : AutoCloseable {
    private var saved = books.getValue(Market.CLOSED)
    val store = fixture.stored
    private var runtime = start()

    private val codec = StoredCodec(lease.checked, lease.nativeBindings)

    /** The schedules alone, which start work without anyone doing it. */
    val calendars = CalendarEvents(store, codec, lease, fixture.clock, fixture.execution::load)

    private fun start() = StoredRuleRuntime(store, lease, published = fixture.execution::load, clock = fixture.clock)

    val rotate = named.getValue("rotate")
    val publication get() = checkNotNull(store.publication())

    fun save(market: Market) {
        val next = books.getValue(market)
        val delta = AuthoringViewDelta(next.filter { (id, record) -> saved[id] != record }, removedResources = saved.keys - next.keys)
        fixture.views.install(fixture.views.prepare(delta))
        saved = next
    }

    /** Publishes [market] while the realm looks away, so nothing has seen it yet. */
    suspend fun release(market: Market) {
        save(market)
        runtime.install(fixture.release().publication.value)
    }

    /** Deletes `rotate` in the saved content and has that reviewed. */
    suspend fun remove() {
        save(Market.CLOSED)
        fixture.publisher.refresh()
    }

    /** Publishes what was reviewed, and does [meanwhile] from the moment that it holds back what goes. */
    suspend fun publish(meanwhile: suspend () -> Unit = {}) =
        fixture.publisher.publish(fixture.ready().candidate) { if (it.state == PublicationState.ACTIVATING) meanwhile() }

    /** Starts the realm anew over what is stored, with nothing read before. */
    suspend fun restart() {
        runtime.close()
        fixture.restart()
        runtime = start()
        runtime.install(publication)
    }

    suspend fun drain() = withTimeout(30_000) { while (runtime.step()) Unit }

    /** Lets [passed] go by without the realm looking, and then has it look for a few seconds. */
    suspend fun after(passed: Duration) {
        time += passed
        repeat(LOOKS) {
            drain()
            time += 1.seconds
        }
        time += (-LOOKS).seconds
    }

    /** Has the realm start what is due without doing it. */
    suspend fun admit() = calendars.start(publication, fixture.clock.instant())

    fun waitsFor(): JavaInstant? = slot()?.deadline?.at

    fun slot(): StoredSlot? = store.slots(setOf(CalendarSubscription(rotate.chained).encoded)).values.singleOrNull()

    suspend fun held(name: String): Any? {
        val values = fixture.execution.load(publication, lease)
        val variable = ResourceIdentity<Variable<Unit, Any>>(named.getValue(name).toResourceId())
        val place = variableValue(variable, Unit).place
        val row = store.get(StoredCodec(values.catalog, values.bindings).wire(place).address()) ?: return null
        return values.decode(place.declaration as Declaration.Content, DataValue.serializer.fromJson(row))
    }

    /** The links that wait for a server. */
    fun waiting() = store.waiting(codec)

    /** Does what is due, and then a server starts the links of that. */
    suspend fun drainAndStart(): List<ResourceId> {
        drain()
        return store.startLinks(codec).map { it.event.toSkir() }
    }

    val refusals: List<String> get() = store.refusals(10).map { it.reason }

    override fun close() = runtime.close()

    private companion object {
        const val LOOKS = 3
    }
}

private fun market(
    name: String,
    market: Market,
    named: MutableMap<String, ResourceId>,
    beside: Recurrence?,
) = setup(name) {
    library {
        books.book("market") {
            title("Market")
            val last =
                pages.staticPage("stock") {
                    for (key in listOf("offer", "rotations")) {
                        named[key] =
                            elements
                                .variable<Unit, Int>(key, ScalarKind.UNIT.use, intUse) {
                                    this.name(key)
                                    holds(oneValue(intUse, Var.Value(0)))
                                    if (key == "rotations") {
                                        requirements(listOf(Requirement(Var.Computed(Formula("value < 1000")), Var.Value("Too many"))))
                                    }
                                }.id
                                .toSkir()
                    }
                    elements
                        .variable<Unit, Instant>("last", ScalarKind.UNIT.use, ScalarKind.TIMESTAMP.use) {
                            this.name("last")
                            holds(oneValue(ScalarKind.TIMESTAMP.use, Var.Value(Instant.fromEpochSeconds(0))))
                        }.also { named["last"] = it.id.toSkir() }
                }
            pages.sequencePage("events") {
                beside?.let { schedule ->
                    elements.calendarEventEntry("a_beside") {
                        this.name("a_beside")
                        schedule(schedule)
                    }
                }
                market.schedule?.let { schedule ->
                    named["rotate"] =
                        elements
                            .calendarEventEntry("rotate") {
                                this.name("rotate")
                                schedule(schedule)
                                changes(Var.Computed(Formula(market.changes)))
                            }.id
                            .toSkir()
                }
                market.soldOut?.let { moment ->
                    elements.deadlineEventEntry<Unit, Instant>("sold_out", ScalarKind.UNIT.use, ScalarKind.TIMESTAMP.use) {
                        this.name("sold_out")
                        variable = last
                        deadline(Var.Computed(Formula(moment)))
                    }
                }
            }
        }
    }
}

/** Runs [body] on a market that is closed. When [beside] is given, another event always follows that schedule. */
private suspend fun market(
    name: String,
    beside: Recurrence? = null,
    body: suspend MarketRealm.() -> Unit,
) {
    val named = linkedMapOf<String, ResourceId>()
    val versions = Market.entries.associateWith { market(name, it, named, beside) }
    withSetup(versions.getValue(Market.CLOSED), catalog = MARKET_CATALOG) {
        settle()
        val books = linkedMapOf(Market.CLOSED to resources)
        Market.entries.zipWithNext { from, to ->
            changeSetup(versions.getValue(from), versions.getValue(to))
            settle()
            books[to] = resources
        }
        val time = TestTimeSource()
        val lease = views.read { it.catalog.retain() } as RealmCatalogLease
        val fixture = PublicationFixture(books.getValue(Market.CLOSED), catalog = lease.retain(), clock = time.storedClock())
        try {
            MarketRealm(fixture, lease, time, named, books).use { it.body() }
        } finally {
            fixture.close()
            lease.close()
        }
    }
}

/** What the realm does on a schedule. It is 24 December 2026, 18:00, when the market is published. */
val CalendarEventsTest by testSuite {
    test("a published offer rotates each week at the same moment while nobody plays, also when the realm restarts") {
        market("weekly") {
            release(Market.WEEKLY)
            after(6.days)
            held("rotations") shouldBe null

            after(1.days)
            held("rotations") shouldBe 1
            held("last") shouldBe Instant.parse("2026-12-31T18:00:00Z")
            val offer = held("offer")
            restart()
            after(6.days)
            held("offer") shouldBe offer

            after(1.days)
            held("rotations") shouldBe 2
            held("last") shouldBe Instant.parse("2027-01-07T18:00:00Z")
            held("offer") shouldNotBe offer
            refusals.shouldBeEmpty()
        }
    }

    test("weeks that passed while the realm was down rotate once, for the last of them, and the next comes on time") {
        market("missed") {
            release(Market.WEEKLY)
            // It went down before it saw what was published.
            time += 30.days
            restart()
            after(0.seconds)
            held("rotations") shouldBe 1
            held("last") shouldBe Instant.parse("2027-01-21T18:00:00Z")
            // Two days late does not make the next one two days late.
            waitsFor() shouldBe JavaInstant.parse("2027-01-28T18:00:00Z")
            after(5.days)
            held("last") shouldBe Instant.parse("2027-01-28T18:00:00Z")

            time += 1000.days
            restart()
            after(0.seconds)
            held("rotations") shouldBe 3
            held("last") shouldBe Instant.parse("2029-10-18T18:00:00Z")
            waitsFor() shouldBe JavaInstant.parse("2029-10-25T18:00:00Z")
        }
    }

    test("an offer of each Sunday morning rotates once for the Sundays the realm missed, and stays at nine when the clocks change") {
        market("sunday") {
            release(Market.SUNDAY)
            after(3.days)
            held("rotations") shouldBe 1
            held("last") shouldBe Instant.parse("2026-12-27T08:00:00Z")
            held("offer") shouldBe 5

            // It is down for thirteen Sundays, up to Wednesday 31 March. The clocks went forward on the last of them.
            time += 94.days
            restart()
            held("offer") shouldBe 5
            after(0.seconds)
            held("rotations") shouldBe 2
            held("last") shouldBe Instant.parse("2027-03-28T07:00:00Z")
            held("offer") shouldBe 10
            waitsFor() shouldBe JavaInstant.parse("2027-04-04T07:00:00Z")

            restart()
            after(3.days)
            held("rotations") shouldBe 2
            held("offer") shouldBe 10
            after(1.days)
            held("rotations") shouldBe 3
            held("last") shouldBe Instant.parse("2027-04-04T07:00:00Z")
            held("offer") shouldBe 15
            store.work(10).shouldBeEmpty()
            refusals.shouldBeEmpty()
        }
    }

    test("moments that pass while an earlier one is not done make one rotation, after it") {
        market("busy") {
            release(Market.WEEKLY)
            admit()
            time += 7.days
            admit() shouldBe true
            val running = store.work(10).single()
            time += 15.days
            admit() shouldBe false
            store.work(10) shouldBe listOf(running)

            after(0.seconds)
            held("rotations") shouldBe 2
            held("last") shouldBe Instant.parse("2027-01-14T18:00:00Z")
        }
    }

    test("a moment starts once, however many look at it together") {
        market("together") {
            release(Market.WEEKLY)
            admit()
            time += 7.days
            coroutineScope { List(8) { async(Dispatchers.IO) { admit() } }.awaitAll() }.count { it } shouldBe 1
            store.work(10) shouldHaveSize 1
        }
    }

    test("a look that is overtaken by the whole run does not start its moment again") {
        market("late") {
            release(Market.WEEKLY)
            admit()
            time += 7.days
            val seen = checkNotNull(slot())
            after(0.seconds)
            store.advance(publication, seen, seen, passed = seen.deadline.at) shouldBe false
            after(0.seconds)
            held("rotations") shouldBe 1
        }
    }

    test("a week has one offer, however often it is tried") {
        market("tried") {
            release(Market.WEEKLY)
            admit()
            time += 7.days
            admit()
            val work = store.work(10).single()
            val offers =
                List(3) {
                    time += 1.seconds
                    val view = store.view(publication, emptyMap())
                    calendars.evaluate(work, view)
                    view.result().changes
                }
            offers.first().size shouldBe 3
            offers.distinct() shouldHaveSize 1
        }
    }

    test("an edit beside the schedule keeps its next moment, and another schedule starts after the publication") {
        market("edited") {
            release(Market.WEEKLY)
            after(0.seconds)
            val waiting = slot()
            release(Market.DOUBLED)
            after(0.seconds)
            slot() shouldBe waiting

            after(7.days)
            held("rotations") shouldBe 2

            // The moment of the old schedule passes before anyone looks, and the new one never had it.
            time += 7.days
            release(Market.DAILY)
            after(0.seconds)
            held("rotations") shouldBe 2
            waitsFor() shouldBe JavaInstant.parse("2027-01-08T18:00:00Z")
            after(1.days)
            held("rotations") shouldBe 3
            held("last") shouldBe Instant.parse("2027-01-08T18:00:00Z")
        }
    }

    test("a look that began before a publication starts nothing in it") {
        market("overtaken") {
            release(Market.WEEKLY)
            after(0.seconds)
            val overtaken = publication
            release(Market.DOUBLED)
            time += 7.days
            calendars.start(overtaken, fixture.clock.instant()) shouldBe false
            store.work(10).shouldBeEmpty()
        }
    }

    test("an event goes with one publish, also while one of its moments runs, which is done first") {
        market("removed") {
            release(Market.WEEKLY)
            after(0.seconds)
            release(Market.CLOSED)
            slot() shouldBe null
            after(30.days)
            held("rotations") shouldBe null

            release(Market.WEEKLY)
            after(0.seconds)
            waitsFor() shouldBe JavaInstant.parse("2027-01-30T18:00:00Z")
            time += 7.days
            admit()
            remove()
            coroutineScope { publish { launch { drainAndStart() } } }.shouldBeInstanceOf<PublicationResult.Activated>()
            held("rotations") shouldBe 1
            slot() shouldBe null
            store.work(10).shouldBeEmpty()
        }
    }

    test("a moment that starts between the review and the publish is done first too") {
        market("raced") {
            release(Market.WEEKLY)
            after(0.seconds)
            remove()
            time += 7.days
            admit()
            coroutineScope { publish { launch { drainAndStart() } } }.shouldBeInstanceOf<PublicationResult.Activated>()
            held("rotations") shouldBe 1
            slot() shouldBe null
        }
    }

    test("an event goes once a server started the links of its last moment") {
        market("told") {
            release(Market.WEEKLY)
            after(7.days)
            waiting() shouldHaveSize 1
            remove()
            var stood = false
            var started: List<ResourceId> = emptyList()
            coroutineScope {
                publish {
                    launch {
                        // Long enough for a release that does not wait to be through.
                        delay(500.milliseconds)
                        stood = slot() != null
                        started = drainAndStart()
                    }
                }
            }.shouldBeInstanceOf<PublicationResult.Activated>()
            stood shouldBe true
            started shouldBe listOf(rotate)
            slot() shouldBe null
        }
    }

    test("an event goes at once when no server started the links of its last moment in time") {
        market("missed") {
            release(Market.WEEKLY)
            after(7.days)
            time += 10.seconds
            remove()
            withTimeoutOrNull(4.seconds) { publish() }.shouldBeInstanceOf<PublicationResult.Activated>()
            slot() shouldBe null
            waiting() shouldHaveSize 1
        }
    }

    test("an event goes without the links of a moment that just was when no server takes them") {
        market("unheard") {
            release(Market.WEEKLY)
            after(7.days)
            remove()
            withTimeoutOrNull(1.seconds) { publish() } shouldBe null
            slot() shouldNotBe null
            remove()
            publish().shouldBeInstanceOf<PublicationResult.Activated>()
            slot() shouldBe null
        }
    }

    test("an event that is being removed starts no next moment, and one that stays does") {
        market("held", beside = FixtureRounds(7.days)) {
            release(Market.WEEKLY)
            after(0.seconds)
            time += 7.days
            admit()
            remove()
            var started: List<String?> = emptyList()
            publish {
                drain()
                time += 7.days
                admit()
                started = store.work(10).map { it.deadline?.subscription }
            }.shouldBeInstanceOf<PublicationResult.Activated>()
            started shouldHaveSize 1
            started shouldNotContain CalendarSubscription(rotate.chained).encoded
            held("rotations") shouldBe 1
            slot() shouldBe null
            store.work(10).map { it.deadline?.subscription } shouldBe started
        }
    }

    test("a moment that does not end goes with its event, and whoever still worked on it changes nothing") {
        market("endless") {
            release(Market.WEEKLY)
            after(0.seconds)
            time += 7.days
            admit()
            val work = store.work(10).single()
            val view = store.view(publication, emptyMap())
            calendars.evaluate(work, view)
            remove()
            publish().shouldBeInstanceOf<PublicationResult.Activated>()
            slot() shouldBe null
            store.work(10).shouldBeEmpty()

            store.complete(work, view.result()) shouldBe false
            after(7.days)
            held("rotations") shouldBe null
        }
    }

    test("an event whose removal is refused goes on with its schedule") {
        market("kept") {
            release(Market.WEEKLY)
            after(0.seconds)
            time += 7.days
            admit()
            remove()
            publish {
                drain()
                time += 7.days
                admit() shouldBe false
                fixture.engineInputs = EngineImplementationInputs(token = InputToken(value = "newer"))
            }.shouldBeInstanceOf<PublicationResult.Blocked>()
            after(0.seconds)
            held("rotations") shouldBe 2
            held("last") shouldBe Instant.parse("2027-01-07T18:00:00Z")
        }
    }

    test("a moment that makes a deadline event wait while both are being removed keeps both, and the creator is told why") {
        market("armed") {
            release(Market.SELLING)
            after(0.seconds)
            val selected = publication
            time += 7.days
            admit()
            remove()
            val blocked = coroutineScope { publish { launch { drainAndStart() } } }.shouldBeInstanceOf<PublicationResult.Blocked>()
            blocked.blockers.all
                .single()
                .details
                .run { code to message } shouldBe
                (
                    "deadline_still_waiting" to
                        "`sold_out` still has to run for 1 stored value of `last`. " +
                        "Let them finish or cancel them before it goes or uses another variable."
                )
            fixture.results
                .latestReport()
                ?.state
                .shouldBeInstanceOf<PublicationState.BlockedWrapper>()

            publication shouldBe selected
            held("rotations") shouldBe 1
            after(7.days)
            held("rotations") shouldBe 2
        }
    }

    test("a removal that is cancelled while it waits is interrupted, and leaves the event and its running moment as they were") {
        market("interrupted") {
            release(Market.WEEKLY)
            after(0.seconds)
            val selected = publication
            time += 7.days
            admit()
            val running = store.work(10).single()
            remove()
            shouldThrow<CancellationException> {
                coroutineScope {
                    val removal = this
                    publish { launch { removal.cancel() } }
                }
            }
            fixture.results.latestReport()?.state shouldBe PublicationState.INTERRUPTED
            publication shouldBe selected
            store.work(10) shouldBe listOf(running)

            restart()
            after(7.days)
            held("rotations") shouldBe 2
        }
    }

    test("each moment leaves its links waiting once for a server, also when the realm restarts, and weeks it was down wait once") {
        market("links") {
            release(Market.WEEKLY)
            after(6.days)
            waiting().shouldBeEmpty()
            after(1.days)
            val first = waiting().single()
            first.event.toSkir() shouldBe rotate
            first.refused shouldBe null
            restart()
            after(1.days)
            waiting() shouldBe listOf(first)

            time += 30.days
            restart()
            after(0.seconds)
            val last = waiting().single()
            last.id shouldNotBe first.id
        }
    }

    test("a refused rotation changes nothing, says to the links why, and leaves the next one to its time") {
        market("refused") {
            release(Market.FULL)
            after(7.days)
            waiting().map { it.event.toSkir() to it.refused } shouldBe listOf(rotate to "Too many")
            held("offer") shouldBe null
            after(7.days)
            refusals shouldBe listOf("Too many", "Too many")
            waitsFor() shouldBe JavaInstant.parse("2027-01-14T18:00:00Z")
        }
    }

    test("a schedule that fails stands still and holds up nothing else") {
        market("stuck", beside = FixtureRounds(Duration.ZERO)) {
            release(Market.WEEKLY)
            after(7.days)
            held("rotations") shouldBe 1
        }
    }
}
