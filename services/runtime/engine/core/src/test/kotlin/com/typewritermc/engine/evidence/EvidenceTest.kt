package com.typewritermc.engine.evidence

import com.typewritermc.authoring.of
import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.testing.LostReply
import com.typewritermc.engine.delivery.testing.shared
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.refuse
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.GuardEntry
import com.typewritermc.engine.events.testing.Knock
import com.typewritermc.engine.events.testing.LivePlayers
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.originOf
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.published
import com.typewritermc.engine.events.testing.sessionOf
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.stored.probe
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.link
import com.typewritermc.engine.values.testing.pagedBook
import com.typewritermc.engine.values.testing.reading
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.engine.values.testing.text
import com.typewritermc.engine.values.testing.things
import com.typewritermc.engine.values.testing.variable
import com.typewritermc.events.Candidate
import com.typewritermc.events.EventContext
import com.typewritermc.events.EventReason
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Outcome
import com.typewritermc.events.Param
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.deny
import com.typewritermc.events.pass
import com.typewritermc.events.ruleType
import com.typewritermc.evidence.ChainRoot
import com.typewritermc.evidence.EvidenceGap
import com.typewritermc.evidence.EvidenceLane
import com.typewritermc.evidence.EvidenceReasons
import com.typewritermc.evidence.EvidenceRecord
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.evidence.Inspection
import com.typewritermc.evidence.InspectionAccess
import com.typewritermc.evidence.InspectionAnswer
import com.typewritermc.evidence.InspectionRequest
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.thingType
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.IdDefinition
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.live.LiveAnswer
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Because
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Kept
import com.typewritermc.stored.Local
import com.typewritermc.stored.Refused
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteContext
import com.typewritermc.stored.WriteRun
import com.typewritermc.stored.attempt
import com.typewritermc.types.ResourceId
import com.typewritermc.types.Type
import com.typewritermc.types.nullable
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.comparables.shouldBeLessThanOrEqualTo
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import io.kotest.matchers.string.shouldNotContain
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Deferred
import skirout.editor.v1.compiled_content.CompiledEdgeOrigin
import skirout.editor.v1.evidence.EvidenceCursor
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.editor.v1.typed_value.PortableValue
import java.time.Instant
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread
import kotlin.reflect.typeOf
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

private val ENDED = setOf(EvidenceStep.Skipped, EvidenceStep.Failed)

/** What the runtime tells of its own decisions, and to whom. */
val EvidenceTest by testSuite {
    test("WHY-2 two equal source events keep their distinct identities when a remote rule hears them") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val session = sessions.player()
        val chat = plainSource(Said::class)
        val source =
            DeliveryEngine.start(sessions, "engine-a", parts = listOf(chat, shared(Said::class), Permits()), hears = emptySet())
        val reader =
            DeliveryEngine.start(sessions, "engine-b", parts = listOf(shared(Said::class), Permits()), hears = setOf(Said::class))
        sessions.joined(source.engine, session)
        sessions.joined(reader.engine, Session(session.protagonist, SessionId("panel")))
        repeat(1000) { if (!chat.open) sessions.store.advance(5.milliseconds) }
        chat.open shouldBe true
        val lane = EvidenceLane.Player(session.protagonist)
        val inspector = viewer("inspector")
        listOf(source, reader).forEach { it.evidence.read(inspector, lane).shouldBeInstanceOf<InspectionAnswer.Page>() }

        repeat(2) { chat.fire(Said(session.protagonist, "hello")) }
        sessions.store.advance(SessionHarness.DEMAND_GRACE * 2)
        reader.heard shouldBe listOf("hello", "hello")

        suspend fun DeliveryEngine.occurrences(step: EvidenceStep) =
            evidence
                .read(inspector, lane)
                .shouldBeInstanceOf<InspectionAnswer.Page>()
                .page.records
                .filter { it.event == Said::class.java.name && it.step == step }
                .map { it.occurrence }

        val raised = source.occurrences(EvidenceStep.Received)
        raised.distinct() shouldHaveSize 2
        raised.map { it.source }.distinct() shouldBe listOf(OccurrenceSource.Service(DeliveryEngine.serviceOf("engine-a")))
        raised.map { it.run }.distinct() shouldBe listOf(source.engine.activation)
        reader.occurrences(EvidenceStep.Finished) shouldBe raised
        reader.close()
        source.close()
    }

    val player = protagonist("player")
    val other = protagonist("other")
    val playerLane = EvidenceLane.Player(player)
    val otherLane = EvidenceLane.Player(other)

    test("WHY-1 two equal starts run once and name both causes, and inspecting them reads and changes nothing") {
        suspend fun play(inspected: Boolean): Pair<List<Any?>, List<EvidenceRecord>> {
            val said = plainSource(Said::class)
            val reached = StepsReached()
            val inputs = CountedInput()
            val greeting = Var.Computed<Boolean, EventContext<Said>>(formula("event.message == \"hello\""))
            return EventHarness(
                said,
                Event_startHandler(),
                reached.handler,
                inputs,
                after(Said::class, Param.Value("counted", typeOf<Int>())) { _, _ -> },
                Permits(),
                held = setOf(player),
                // The chains of both messages record at the same time otherwise, and evidence drops what it is too busy for.
                workers = 1,
            ).use { events ->
                events.publish(
                    FormulaPublication(saidEntry("on hello", greeting, next = listOf("reward")), stepEntry("reward")).content(),
                )
                events.settled()
                if (inspected) events.page(playerLane)

                val outcomes = List(2) { said.fire(Said(player, "hello"), originOf(player)) }
                repeat(3) { events.tick() }

                val seen = listOf(outcomes, reached.runs.toList(), inputs.resolved, said.opens, said.changes.toList(), events.revision)
                seen to if (inspected) events.page(playerLane).records else emptyList()
            }
        }

        val (unwatched, _) = play(inspected = false)
        val (watched, records) = play(inspected = true)

        watched shouldBe unwatched
        watched[1] shouldBe listOf("reward" to player)
        val sources = records.filter { it.step == EvidenceStep.Received }.map { it.occurrence }
        sources.toSet() shouldHaveSize 2
        // Each message also runs the start rule for this entry and finds its condition false, which starts nothing.
        val reward = records.filter { it.entry == ResourceId("reward") && it.event == TriggeredEvent::class.java.name }
        reward.map { it.occurrence }.toSet() shouldHaveSize 1
        reward.filter { it.step == EvidenceStep.Merged }.map { it.causes } shouldBe listOf(sources.toSet())
        // Whichever record of the run is read, it names both.
        reward.count { it.step == EvidenceStep.Started } shouldBe 1
        val merged = reward.single { it.step == EvidenceStep.Merged }
        runCatching { (merged.causes as MutableSet<*>).clear() }
        merged.causes shouldBe sources.toSet()
        reward.filter { it.step == EvidenceStep.Started || it.step == EvidenceStep.Finished }.map { it.causes }.toSet() shouldBe
            setOf(sources.toSet())
    }

    test("a queued event names the publication used for execution even when the editor published between ticks") {
        fun applied(id: String) =
            object : EngineContent by EngineContent.EMPTY {
                override val publication = id
            }
        EventHarness(after(Poke::class) { _, _ -> }, Permits(), held = setOf(player)).use { events ->
            events.publish(applied("first"))
            events.page(playerLane)
            events.emit(Poke(player))
            events.publish(applied("second"))
            events.tick()

            val records = events.page(playerLane).records
            records.single { it.step == EvidenceStep.Queued }.publication shouldBe "first"
            records.single { it.step == EvidenceStep.Finished }.publication shouldBe "second"
        }
    }

    test("why a way ended names the publication that way was read from, also when it was applied while the entry before it ran") {
        val said = plainSource(Said::class)

        fun content(
            id: String,
            isOpen: Boolean,
        ) = FormulaPublication(
            saidEntry("start", next = listOf("first")),
            stepEntry("first", triggers = listOf(link("second", Var.Value(isOpen)))),
            stepEntry("second"),
        ).content(publication = id)
        lateinit var publishes: () -> Unit
        val reached =
            StepsReached {
                publishes()
                it.complete()
            }
        EventHarness(said, Event_startHandler(), reached.handler, Permits(), held = setOf(player), workers = 1).use { events ->
            publishes = { events.publish(content("later", isOpen = false)) }
            events.publish(content("earlier", isOpen = true))
            events.page(playerLane)
            said.fire(Said(player, "hello"), originOf(player))
            repeat(3) { events.tick() }

            reached.names shouldBe listOf("first")
            val ended = events.page(playerLane).records.filter { it.reason == EvidenceReasons.LINK_CONDITION_NOT_MET }
            ended.map { it.publication } shouldBe listOf("later")
        }
    }

    test("a verdict begins after resolving its inputs and finishes before its outcome is merged") {
        val pokes = plainSource(Poke::class)
        EventHarness(pokes, verdict(Poke::class) { _, _ -> pass() }, Permits(), held = setOf(player)).use { events ->
            events.page(playerLane)
            pokes.fire(Poke(player))

            events
                .page(playerLane)
                .records
                .filter { it.rule != null }
                .map { it.step } shouldBe
                listOf(EvidenceStep.Started, EvidenceStep.Finished, EvidenceStep.Passed)
        }
    }

    test("equal answers from distinct engines count together and retain their individual destinations") {
        EventHarness(Permits()).use { events ->
            events.page(playerLane)
            val occurrence = events.evidence.occurrence(events.evidence.nextId(), player, OccurrenceName("example"))
            val engines = listOf(EngineId("first"), EngineId("second"))
            engines.forEach { occurrence.record(EvidenceStep.Answered, "done", engine = it) }

            val page = events.page(playerLane)
            page.records.map { it.engine } shouldBe engines
            page.counts.filter { it.step == EvidenceStep.Answered }.map { it.times } shouldBe listOf(2L)
        }
    }

    test("a reader holding the evidence store cannot park a gameplay writer") {
        EventHarness(Permits()).use { events ->
            val inspection = events.open(viewer("one"), playerLane)
            val reading = CountDownLatch(1)
            val release = CountDownLatch(1)
            val finished = CountDownLatch(1)
            val selected =
                object : AbstractCollection<Inspection>() {
                    override val size = 1

                    override fun iterator(): Iterator<Inspection> {
                        reading.countDown()
                        release.await()
                        return listOf(inspection).iterator()
                    }
                }
            val occurrence = events.evidence.occurrence(events.evidence.nextId(), player, OccurrenceName("sample"))
            val reader = thread { events.evidence.newest(selected) }
            try {
                reading.await(2, TimeUnit.SECONDS) shouldBe true
                thread {
                    occurrence.record(EvidenceStep.Received)
                    finished.countDown()
                }
                finished.await(1, TimeUnit.SECONDS) shouldBe true
            } finally {
                release.countDown()
                reader.join()
            }
            val page = events.page(playerLane)
            page.records.size + ((page.gap as? EvidenceGap.Evicted)?.records ?: 0L) shouldBe 1L
        }
    }

    test("a throttled last hint asks for another sample even without a game tick") {
        EventHarness(Permits(), ticked = false, held = setOf(player)).use { events ->
            val inspection = events.open(viewer("one"), playerLane)
            val occurrence = events.evidence.occurrence(events.evidence.nextId(), player, OccurrenceName("sample"))
            var requested = false
            events.evidence.moved = { requested = true }

            fun latest() = events.evidence.newest(listOf(inspection))[inspection]

            latest() shouldBe 0L
            events.clock += 10.milliseconds
            occurrence.record(EvidenceStep.Received)
            events.clock += 240.milliseconds
            latest() shouldBe 1L
            events.clock += 5.milliseconds
            occurrence.record(EvidenceStep.Finished)
            events.clock += 5.milliseconds
            requested = false
            latest() shouldBe 1L
            requested shouldBe true
            events.clock += 250.milliseconds
            latest() shouldBe 2L
        }
    }

    test("one rare refusal stays while a rule runs every tick, and what made room is a counted gap") {
        val pokes = plainSource(Poke::class)
        val said = plainSource(Said::class)
        EventHarness(
            pokes,
            said,
            verdict(Poke::class) { _, _ -> pass() },
            verdict(Said::class) { _, _ -> deny(EventReason("muted", "player is muted for swearing")) },
            Permits(),
            limits = EvidenceLimits(records = 20),
            held = setOf(player),
        ).use { events ->
            val start = events.page(playerLane).next
            said.fire(Said(player, "hello")).shouldBeInstanceOf<Outcome.Denied<*>>()
            repeat(500) { pokes.fire(Poke(player)) }
            events.settled()

            val page = events.page(playerLane, start)

            page.records shouldHaveSize 20
            page.records.filter { it.step == EvidenceStep.Denied }.map { it.reason } shouldBe
                listOf(EvidenceReasons.OTHER, EvidenceReasons.OTHER)
            page.gap shouldBe EvidenceGap.Evicted(page.next.sequence - 20)
            page.records.map { it.sequence } shouldBe page.records.map { it.sequence }.sorted()
        }
    }

    test("a busy player takes no room from a quiet one") {
        val pokes = plainSource(Poke::class)
        EventHarness(
            pokes,
            verdict(Poke::class) { _, _ -> pass() },
            Permits(),
            held = setOf(player, other),
            limits = EvidenceLimits(records = 10),
        ).use { events ->
            events.page(playerLane)
            val quiet = events.page(otherLane).next
            pokes.fire(Poke(other))
            repeat(200) { pokes.fire(Poke(player)) }
            events.settled()

            events.page(otherLane, quiet).let { page ->
                page.gap shouldBe EvidenceGap.None
                page.records.map { it.step } shouldBe
                    listOf(EvidenceStep.Received, EvidenceStep.Started, EvidenceStep.Finished, EvidenceStep.Passed, EvidenceStep.Allowed)
            }
            events.page(playerLane).records shouldHaveSize 10
        }
    }

    test("a skipped entry says what was observed: its book, its missing input or its absence") {
        val said = plainSource(Said::class)
        val origins = after(Said::class, Param.Origin()) { _, _ -> }
        EventHarness(said, Event_startHandler(), origins, Permits(), held = setOf(player)).use { events ->
            events.publish(
                FormulaPublication(
                    *pagedBook("open", Var.Value(true)),
                    *pagedBook("closed", Var.Value(false)),
                    saidEntry("start", page = "open page", next = listOf("gated", "missing")),
                    stepEntry("gated", page = "closed page"),
                ).content(),
            )
            events.page(playerLane)
            said.fire(Said(player, "hello"))
            repeat(2) { events.tick() }

            val skipped = events.page(playerLane).records.filter { it.step == EvidenceStep.Skipped }

            skipped.map { it.entry to it.reason } shouldContain (ResourceId("gated") to EvidenceReasons.BOOK_DOES_NOT_APPLY)
            skipped.map { it.entry to it.reason } shouldContain (ResourceId("missing") to EvidenceReasons.ENTRY_NOT_PUBLISHED)
            skipped.filter { it.rule == origins::class.java.name }.map { it.reason } shouldBe listOf(EvidenceReasons.MISSING_ORIGIN)
        }
    }

    test("what needs a thing that was dropped while the chain was on its way does not run and says so, and the ways beside it go on") {
        val party = thingType(ResourceId("Party").toSkir())

        fun <T> reads(
            source: String,
            name: String,
        ) = Var.Computed<T, InteractionContext>(formula(source).reading(name, producer = "make", output = name))
        val makes = Var.Computed<Changes, InteractionContext>(formula("let club = Party()\nlet last = latest", "Party", "latest"))
        val content =
            FormulaPublication(
                saidEntry("start", next = listOf("make")),
                stepEntry(
                    "make",
                    changes = makes,
                    triggers = listOf(link("linked", reads("club.bank == 0", "club")), link("uses"), link("empty"), link("beside")),
                ),
                stepEntry("linked"),
                stepEntry("uses", changes = reads("club.bank += 1", "club")),
                stepEntry("empty", condition = reads("last == null", "last")),
                stepEntry("beside"),
                things("Party", listOf(Parameter("id", Type(IdDefinition.id.use()))), mapOf("bank" to (int to 0))),
                variable<Any?>("latest", party.nullable(), null),
            ).content()
        val codec = StoredCodec(content.values.catalog, content.values.bindings)
        val none = StoredView(emptyMap(), emptyMap(), 0, ready = true)

        /** The entries that ran, and what the player's trace says was skipped, when what was made is still there or not. */
        suspend fun chain(there: Boolean): Pair<Set<String>, Set<Triple<String?, EvidenceStep, String?>>> {
            lateinit var events: EventHarness
            val realm =
                object : Submissions {
                    override suspend fun submit(write: Write): Attempt {
                        if ((write as Changes).keeps.isEmpty()) return Committed
                        val done = codec.probe(codec.encode(write), none, WriteRun.first(Instant.EPOCH), content.values)
                        val made =
                            done.changes.entries.associate { (place, row) ->
                                codec.wire(place) to
                                    content.values.execution.encode(place.declaration as Declaration.Content, checkNotNull(row))
                            }
                        events.stored(made.keys, if (there) made else emptyMap())
                        return Kept(done.kept + ("last" to done.kept.getValue("club")))
                    }

                    override suspend fun submit(write: GuardedWrite): Decision = error("Nothing here is guarded.")
                }
            val said = plainSource(Said::class)
            val reached = StepsReached { it.complete() }
            events = EventHarness(said, Event_startHandler(), reached.handler, Permits(), held = setOf(player), writes = realm)
            return events.use {
                events.publish(content)
                events.page(playerLane)
                said.fire(Said(player, "hello"), originOf(player))
                repeat(3) { events.tick() }
                // An entry without a handler for its event is skipped as well, which says nothing here.
                val skipped = events.page(playerLane).records.filter { it.step in ENDED && it.reason != EvidenceReasons.NO_ENTRY }
                reached.names.toSet() to skipped.mapTo(hashSetOf()) { Triple(it.entry?.value, it.step, it.reason) }
            }
        }

        chain(there = true) shouldBe
            (setOf("make", "linked", "uses", "beside") to setOf(Triple("empty", EvidenceStep.Skipped, EvidenceReasons.CONDITION_NOT_MET)))
        chain(there = false) shouldBe
            (
                setOf("make", "empty", "beside") to
                    setOf("linked", "uses").mapTo(hashSetOf()) { Triple(it, EvidenceStep.Skipped, EvidenceReasons.THING_DROPPED) }
            )
    }

    test("a way that was closed says whose condition was not met, and which of the links it was") {
        val said = plainSource(Said::class)
        EventHarness(said, Event_startHandler(), StepsReached { it.complete() }.handler, Permits(), held = setOf(player)).use { events ->
            val first =
                stepEntry(
                    "first",
                    triggers =
                        listOf(
                            link("reward"),
                            link("reward", Var.Value(false)),
                            link("closed"),
                            link("broken", Var.Computed(formula("nothing"))),
                        ),
                )
            val content =
                FormulaPublication(
                    saidEntry("start", next = listOf("first")),
                    first,
                    stepEntry("reward"),
                    stepEntry("closed", condition = Var.Value(false)),
                    stepEntry("broken"),
                )
            events.publish(content.content())
            events.page(playerLane)
            said.fire(Said(player, "hello"))
            repeat(3) { events.tick() }

            val page = events.page(playerLane)
            val closed =
                page.records.filter {
                    it.reason in
                        setOf(
                            EvidenceReasons.LINK_CONDITION_NOT_MET,
                            EvidenceReasons.CONDITION_NOT_MET,
                        )
                }
            closed.map { Triple(it.entry?.value, it.step, it.reason) } shouldBe
                listOf(
                    Triple("reward", EvidenceStep.Skipped, EvidenceReasons.LINK_CONDITION_NOT_MET),
                    Triple("broken", EvidenceStep.Failed, EvidenceReasons.LINK_CONDITION_NOT_MET),
                    Triple("closed", EvidenceStep.Skipped, EvidenceReasons.CONDITION_NOT_MET),
                )
            // Two links lead to the reward, and only the second one was closed.
            val stored =
                content.graph.edges
                    .filter { it.source.source == ResourceId("first").toSkir() }
                    .map { (it.origin as CompiledEdgeOrigin.RelationWrapper).value.firstLocation }
            val links =
                stored.map {
                    ValueLocation.of(
                        ResourceId("first").toSkir(),
                        ValuePath(segments = checkNotNull(it).segments.dropLast(1)),
                    )
                }
            closed.map { it.link } shouldBe listOf(links[1], links[3], null)
            page.counts.filter { it.reason == EvidenceReasons.LINK_CONDITION_NOT_MET }.map { it.link } shouldBe listOf(links[1], links[3])
        }
    }

    test("a removed step stays identified in skipped records and counts") {
        val said = plainSource(Said::class)
        EventHarness(said, Event_startHandler(), StepsReached().handler, Permits(), held = setOf(player)).use { events ->
            events.publish(FormulaPublication(saidEntry("start", next = listOf("removed")), stepEntry("removed")).content())
            events.page(playerLane)
            said.fire(Said(player, "hello"))
            events.tick()
            events.publish(FormulaPublication(saidEntry("start")).content())
            events.tick()

            val page = events.page(playerLane)
            page.records.filter { it.reason == EvidenceReasons.ENTRY_NOT_PUBLISHED }.map { it.entry } shouldContain ResourceId("removed")
            page.counts.filter { it.reason == EvidenceReasons.ENTRY_NOT_PUBLISHED }.map { it.entry } shouldContain ResourceId("removed")
        }
    }

    test("evidence holds no value of an event, no reason text and no failure text") {
        val said = plainSource(Said::class)
        EventHarness(
            said,
            verdict(Said::class) { event, _ -> deny(EventReason(event.message, "player said ${event.message}")) },
            after(Said::class, Param.Outcome) { event, _ -> error("cannot handle ${event.message}") },
            Permits(),
            held = setOf(player),
        ).use { events ->
            events.page(playerLane)
            said.fire(Said(player, "my-secret"))
            events.tick()

            val page = events.page(playerLane)

            page.records.map { it.step } shouldContain EvidenceStep.Failed
            page.records.first { it.step == EvidenceStep.Denied }.reason shouldBe EvidenceReasons.OTHER
            page.toString() shouldNotContain "my-secret"
            page.toWire().toString() shouldNotContain "my-secret"
        }
    }

    test("counts are kept without an inspection, and records are not") {
        val pokes = plainSource(Poke::class)
        EventHarness(pokes, verdict(Poke::class) { _, _ -> pass() }, Permits(), held = setOf(player)).use { events ->
            repeat(3) { pokes.fire(Poke(player)) }
            events.settled()

            val page = events.page(playerLane)

            page.records shouldBe emptyList()
            page.counts.filter { it.step == EvidenceStep.Passed }.map { it.times } shouldBe listOf(3L)
        }
    }

    test("without a part nobody may read, and one part that refuses or fails is enough") {
        val refusing = listOf(emptyArray(), arrayOf(Permits(), Permits { false }), arrayOf(Permits(), Permits { error("no answer") }))
        refusing.forEach { parts ->
            EventHarness(*parts).use { events ->
                events.evidence.read(viewer("inspector"), playerLane) shouldBe InspectionAnswer.NotPermitted
            }
        }
    }

    test("revoked permission ends recording, and what was recorded is gone also for a later permitted read") {
        val pokes = plainSource(Poke::class)
        var permitted = true
        EventHarness(pokes, verdict(Poke::class) { _, _ -> pass() }, Permits { permitted }, held = setOf(player)).use { events ->
            val before = events.page(playerLane).next
            pokes.fire(Poke(player))
            events.settled()

            permitted = false
            events.evidence.read(viewer("inspector"), playerLane, before) shouldBe InspectionAnswer.NotPermitted
            pokes.fire(Poke(player))
            events.settled()
            permitted = true

            val after = events.page(playerLane, before)
            after.records shouldBe emptyList()
            after.gap shouldBe EvidenceGap.Restarted
        }
    }

    test("one viewer's refusal leaves another viewer of the same player their records") {
        val pokes = plainSource(Poke::class)
        var revoked: Session? = null
        EventHarness(pokes, verdict(Poke::class) { _, _ -> pass() }, Permits { it.viewer != revoked }, held = setOf(player)).use { events ->
            val cursor = events.page(playerLane, viewer = viewer("inspector")).next
            events.page(playerLane, viewer = viewer("observer"))
            pokes.fire(Poke(player))
            events.settled()

            revoked = viewer("observer")
            events.evidence.read(viewer("observer"), playerLane) shouldBe InspectionAnswer.NotPermitted

            events.page(playerLane, cursor, viewer("inspector")).gap shouldBe EvidenceGap.None
            events.page(playerLane, cursor, viewer("inspector")).records shouldHaveSize 5
        }
    }

    test("recording stops when nobody read for the lease, and a later read opens it again and says so") {
        val pokes = plainSource(Poke::class)
        EventHarness(pokes, verdict(Poke::class) { _, _ -> pass() }, Permits(), held = setOf(player)).use { events ->
            val before = events.page(playerLane).next
            events.clock += 31.seconds
            pokes.fire(Poke(player))
            events.settled()

            val repaired = events.page(playerLane, before)
            repaired.records shouldBe emptyList()
            repaired.gap shouldBe EvidenceGap.Restarted

            pokes.fire(Poke(player))
            events.settled()
            events.page(playerLane, repaired.next).records shouldHaveSize 5
        }
    }

    test("a viewer that inspects too many players is refused and takes no place of another") {
        val players = List(5) { protagonist("player $it") }
        EventHarness(Permits(), held = players.toSet(), limits = EvidenceLimits(inspections = 5, perViewer = 4)).use { events ->
            val answers = players.map { events.evidence.read(viewer("inspector"), EvidenceLane.Player(it)) }

            answers.take(4).forEach { it.shouldBeInstanceOf<InspectionAnswer.Page>() }
            answers.last() shouldBe InspectionAnswer.Saturated
            events.evidence.read(viewer("observer"), EvidenceLane.Player(players.last())).shouldBeInstanceOf<InspectionAnswer.Page>()
            events.evidence.read(viewer("third"), EvidenceLane.Player(player)) shouldBe InspectionAnswer.Saturated
        }
    }

    test("the engine bounds inspections even when every viewer follows the same player") {
        EventHarness(Permits(), limits = EvidenceLimits(inspections = 2), held = setOf(player)).use { events ->
            val first = events.open(viewer("one"), playerLane)
            events.open(viewer("two"), playerLane) shouldNotBe first
            events.evidence.read(viewer("three"), playerLane) shouldBe InspectionAnswer.Saturated
            events.open(viewer("one"), playerLane) shouldBe first
            events.clock += 31.seconds
            events.open(viewer("three"), playerLane) shouldNotBe first
        }
    }

    test("a delayed close never ends a replacement inspection of the same lane") {
        EventHarness(Permits()).use { events ->
            val first = events.open(viewer("one"), playerLane)
            events.evidence.close(first)
            val next = events.open(viewer("one"), playerLane)
            next shouldNotBe first

            events.evidence.close(first)

            events.open(viewer("one"), playerLane) shouldBe next
        }
    }

    test("a long window is read page by page without a gap or a repeat") {
        val pokes = plainSource(Poke::class)
        EventHarness(pokes, verdict(Poke::class) { _, _ -> pass() }, Permits(), held = setOf(player)).use { events ->
            events.page(playerLane)
            repeat(10) { pokes.fire(Poke(player)) }
            events.settled()

            val read = mutableListOf<Long>()
            var cursor: EvidenceCursor? = null
            do {
                val page = events.page(playerLane, cursor, limit = 7)
                page.gap shouldBe EvidenceGap.None
                read += page.records.map { it.sequence }
                cursor = page.next
            } while (page.more)

            read shouldContainExactly (1L..50L).toList()
        }
    }

    test("each inspection has a newest record of its own, which ends with it") {
        val pokes = plainSource(Poke::class)
        var revoked: Session? = null
        EventHarness(
            pokes,
            verdict(Poke::class) { _, _ -> pass() },
            NewestEvidence(),
            EvidenceAdvancedLiveShape(),
            Permits { it.viewer != revoked },
            held = setOf(player, other),
        ).use { events ->
            val firstWatch = events.open(viewer("inspector"), playerLane)
            val otherWatch = events.open(viewer("inspector"), otherLane)
            val secondWatch = events.open(viewer("observer"), playerLane)
            setOf(firstWatch, otherWatch, secondWatch) shouldHaveSize 3
            val following = listOf(firstWatch, otherWatch, secondWatch).map { events.observe(LiveValue(it.newest())) }
            events.tick()

            pokes.fire(Poke(other))
            events.clock += 250.milliseconds
            events.tick()
            events.newest(firstWatch) shouldBe present(firstWatch, 0)
            events.newest(otherWatch) shouldBe present(otherWatch, 5)
            events.newest(secondWatch) shouldBe present(secondWatch, 0)

            revoked = viewer("observer")
            events.evidence.read(viewer("observer"), playerLane)
            pokes.fire(Poke(player))
            events.clock += 250.milliseconds
            events.tick()
            events.newest(firstWatch) shouldBe present(firstWatch, 5)
            events.newest(secondWatch) shouldBe LiveAnswer.Absent(Because.Value)

            events.clock += 31.seconds
            events.tick()
            events.newest(firstWatch) shouldBe LiveAnswer.Absent(Because.Value)
            val again = events.open(viewer("inspector"), playerLane)
            again shouldNotBe firstWatch
            events.tick()
            events.newest(firstWatch) shouldBe LiveAnswer.Absent(Because.Value)
            following.forEach(AutoCloseable::close)
        }
    }

    test("the newest record is told at most four times a second and following it adds no evidence") {
        val pokes = plainSource(Poke::class)
        EventHarness(
            pokes,
            verdict(Poke::class) { _, _ -> pass() },
            NewestEvidence(),
            EvidenceAdvancedLiveShape(),
            Permits(),
            held = setOf(player),
        ).use { events ->
            val inspection = events.open(viewer("inspector"), playerLane)
            events.observe(LiveValue(inspection.newest())).use {
                events.tick()
                val told =
                    List(20) {
                        pokes.fire(Poke(player))
                        events.clock += 50.milliseconds
                        events.tick()
                        events.newest(inspection)
                    }
                told.distinct().size shouldBeLessThanOrEqualTo 5

                events.clock += 250.milliseconds
                repeat(5) { events.tick() }
                events.newest(inspection) shouldBe present(inspection, 100)
            }
        }
    }

    test("every step of a chain names the entry it began at and the event that came to it, also behind another step") {
        val said = plainSource(Said::class)
        val reached = StepsReached { it.complete() }.handler
        EventHarness(said, Event_startHandler(), reached, Permits(), held = setOf(player), workers = 1).use { events ->
            events.publish(
                FormulaPublication(
                    saidEntry("on hello", next = listOf("first")),
                    stepEntry("first", next = listOf("second")),
                    stepEntry("second"),
                ).content(),
            )
            events.settled()
            events.page(playerLane)
            said.fire(Said(player, "hello"))
            repeat(4) { events.tick() }

            val records = events.page(playerLane).records
            val began = ChainRoot(ResourceId("on hello"), Said::class.java.name)
            listOf("first", "second").forEach { step ->
                val started = records.single { it.entry == ResourceId(step) && it.step == EvidenceStep.Started }
                started.root shouldBe began
            }
            records.filter { it.event == Said::class.java.name }.map { it.root }.toSet() shouldBe setOf(null)
        }
    }

    test("a chain that goes on over a publish still names what began it, also when a value it kept is taken away") {
        val said = plainSource(Said::class)
        val start = saidEntry("on hello", next = listOf("first"))
        val before = stepEntry("first", next = listOf("old"), changes = Var.Computed(formula("let bonus = \"five\"")))
        val earlier = FormulaPublication(start, before, stepEntry("old")).content(publication = "earlier")
        val later =
            FormulaPublication(
                start,
                stepEntry("first", next = listOf("new")),
                stepEntry("new", next = listOf("last")),
                stepEntry("last"),
            ).content(publication = "later")
        lateinit var publishes: () -> Unit
        val writes =
            object : Submissions {
                override suspend fun submit(write: Write): Attempt {
                    publishes()
                    return Kept(mapOf("bonus" to PortableValue(actualType = text, payload = DataValue.StringValueWrapper("five"))))
                }

                override suspend fun submit(write: GuardedWrite): Decision = error("Nothing here is guarded.")
            }
        val reached = StepsReached { it.complete() }
        val steps = reached.handler
        EventHarness(said, Event_startHandler(), steps, Permits(), writes = writes, held = setOf(player), workers = 1).use { events ->
            publishes = { events.publish(later) }
            events.publish(earlier)
            events.page(playerLane)
            said.fire(Said(player, "hello"), originOf(player))
            repeat(5) { events.tick() }

            reached.names shouldBe listOf("first", "new", "last")
            val began = ChainRoot(ResourceId("on hello"), Said::class.java.name)
            val started = events.page(playerLane).records.filter { it.step == EvidenceStep.Started && it.entry?.value in reached.names }
            started.associate { it.entry to it.root } shouldBe reached.names.associate { ResourceId(it) to began }
        }
    }

    test("a page has the clock of the engine that recorded it, so nobody compares its records with a clock of their own") {
        EventHarness(after(Poke::class) { _, _ -> }, Permits(), held = setOf(player)).use { events ->
            events.page(playerLane).now shouldBe events.clock.instant()
            events.page(playerLane).toWire().now shouldBe events.clock.instant()
        }
    }

    test("a session's events are the evidence of its player, and an event about nobody is the engine's own") {
        val knocks = plainSource(Knock::class)
        EventHarness(knocks, after(Knock::class) { _, _ -> }, Permits(), held = setOf(player)).use { events ->
            events.page(playerLane)
            events.page(EvidenceLane.Engine)
            knocks.fire(Knock(sessionOf(player)))
            events.tick()

            events.page(playerLane).records.map { it.step } shouldContain EvidenceStep.Finished
            events.page(EvidenceLane.Engine).records shouldBe emptyList()
        }
    }

    test("a stored write is told as submitted and as decided, and the rule does not wait for it") {
        val replies = List(2) { CompletableDeferred<Decision>() }
        val writes = ScriptedWrites(replies)
        val said = plainSource(Said::class)
        val saves = after(Said::class) { _, _ -> NoWrite.attempt().let { } }
        EventHarness(said, saves, Permits(), writes = writes, held = setOf(player)).use { events ->
            events.settled()
            events.page(playerLane)

            repeat(2) {
                said.fire(Said(player, "hello"))
                events.tick()
            }
            val before = events.page(playerLane)
            replies[0].complete(Committed)
            replies[1].complete(Refused("player may not have it"))
            val after = events.page(playerLane, before.next)

            val ran = listOf(EvidenceStep.Started, EvidenceStep.Submitted, EvidenceStep.Finished)
            before.records.filter { it.step in ran && it.rule != null }.map { it.step } shouldBe ran + ran
            after.records.map { it.step to it.reason } shouldBe listOf(EvidenceStep.Committed to null, EvidenceStep.Refused to null)
        }
    }

    test("a refused entry is told with how far it was, and never with the text for the player") {
        val said = plainSource(Said::class)
        val reached = StepsReached { step -> if (step.event.entry.name == "crossing") step.refuse("player may not cross") }
        EventHarness(said, Event_startHandler(), reached.handler, LivePlayers(player), Permits(), held = setOf(player)).use { events ->
            events.publish(FormulaPublication(saidEntry("start", next = listOf("crossing")), stepEntry("crossing")).content())
            events.page(playerLane)
            said.fire(Said(player, "go"))
            repeat(2) { events.tick() }

            events
                .page(playerLane)
                .records
                .filter { it.step == EvidenceStep.Refused }
                .map { it.entry to it.reason } shouldBe listOf(ResourceId("crossing") to EvidenceReasons.ACTION_REFUSED)
        }
    }

    test("recording a busy engine stays cheap and bounded") {
        val rule =
            verdict(
                Poke::class,
                Param.Candidate(GuardEntry::class.ruleType()),
            ) { _, values -> pass().also { values.single() as Candidate<*> } }
        val pokes = plainSource(Poke::class)
        EventHarness(pokes, rule, Permits(), held = setOf(player)).use { events ->
            events.publish(published(GuardEntry<Poke>()))
            events.page(playerLane)
            val costs = listOf(false, true).associateWith { nanosPerRecord(events, record = it) }
            println("evidence: ${costs[true]} ns per record while inspected, ${costs[false]} ns while only counted")
            val page = events.page(playerLane)
            val bytes =
                skirout.editor.v1.evidence.EvidencePage.serializer
                    .toBytes(page.toWire())
                    .size
            println("evidence: a page of ${page.records.size} records and ${page.counts.size} counts is $bytes bytes")
            // Far above what it costs, so only a change of its order of growth fails this.
            costs.getValue(true) shouldBeLessThanOrEqualTo 100_000
        }
    }
}

val CrossEngineEvidenceTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("after a lost reply both engines record the same occurrence once, with its answer") {
        SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER).use { sessions ->
            sessions.createBucket()
            val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(Permits()))
            val sender = DeliveryEngine.start(sessions, "engine-b", parts = listOf(Permits())) { LostReply(it) }
            val session = sessions.player()
            sessions.joined(holder.engine, session)
            val lane = EvidenceLane.Player(session.protagonist)
            listOf(holder, sender).forEach { it.evidence.read(viewer("inspector"), lane) }

            sender.send(Said(session.protagonist, "hello"))

            fun InspectionAnswer.of(step: EvidenceStep) =
                shouldBeInstanceOf<InspectionAnswer.Page>().page.records.single { it.step == step }
            val there = holder.evidence.read(viewer("inspector"), lane)
            val here = sender.evidence.read(viewer("inspector"), lane)
            val sent = here.of(EvidenceStep.Sent).occurrence
            there
                .shouldBeInstanceOf<InspectionAnswer.Page>()
                .page
                .toWire()
                .recorder shouldBe holder.engine.activation
            sent.run shouldBe sender.engine.activation
            sent.source shouldBe OccurrenceSource.Service(DeliveryEngine.serviceOf("engine-b"))
            there.of(EvidenceStep.Received).occurrence shouldBe sent
            there.of(EvidenceStep.Finished).occurrence shouldBe sent
            here.of(EvidenceStep.Answered).let { (it.reason to it.engine) shouldBe ("done" to EngineId("engine-a")) }
            val answer = here.of(EvidenceStep.Answered)
            println("delivery: ${sent.id} finished on ${answer.engine?.value}, sender observed ${answer.reason}")
            holder.close()
            sender.close()
        }
    }
}

/** The cost of telling one record into a full window, or of only counting it. */
private fun nanosPerRecord(
    events: EventHarness,
    record: Boolean,
): Long {
    val about = if (record) protagonist("player") else protagonist("nobody watches")
    val occurrence = events.evidence.occurrence(events.evidence.nextId(), about, OccurrenceName("busy"))
    val rounds = 200_000

    fun round() = repeat(rounds) { occurrence.record(EvidenceStep.Passed, reason = REASONS[it % REASONS.size]) }
    round()
    val before = System.nanoTime()
    round()
    return (System.nanoTime() - before) / rounds
}

private val REASONS = List(40) { "reason_$it" }

private class Permits(
    private val permits: (InspectionRequest) -> Boolean = { true },
) : InspectionAccess {
    override suspend fun permits(request: InspectionRequest) = permits.invoke(request)
}

private object NoWrite : Write {
    override fun WriteContext.run() = Unit
}

/** Takes each stored write and decides it when its reply comes. */
private class ScriptedWrites(
    private val replies: List<Deferred<Decision>>,
) : Submissions {
    private val taken = AtomicInteger()

    override suspend fun submit(write: Write): Attempt = Local(replies[taken.getAndIncrement()])

    override suspend fun submit(write: GuardedWrite): Decision = error("No rule here has a guarded write.")
}

/** An input of a rule that counts how often the runtime asked for it. */
private class CountedInput : RuleProvider {
    private val asked = AtomicInteger()
    val resolved: Int get() = asked.get()
    override val id = "test.counted"
    override val inputs = emptyList<RuleInput>()
    override val result = typeOf<Int>()
    override val effectful = true

    override fun peek(values: List<Any?>) = RuleAnswer.Ready(asked.incrementAndGet())

    override suspend fun resolve(values: List<Any?>): Any = asked.incrementAndGet()
}

private fun viewer(name: String) = Session(Protagonist(PrincipalId(PrincipalId.USER, name)), SessionId("$name's tab"))

private suspend fun EventHarness.page(
    lane: EvidenceLane,
    after: EvidenceCursor? = null,
    viewer: Session = viewer("inspector"),
    limit: Int = 200,
) = evidence.read(viewer, lane, after, limit).shouldBeInstanceOf<InspectionAnswer.Page>().page

private suspend fun EventHarness.open(
    viewer: Session,
    lane: EvidenceLane,
): Inspection = evidence.read(viewer, lane).shouldBeInstanceOf<InspectionAnswer.Page>().inspection

private val HARNESS = Engine(EngineId("harness"))

private fun Inspection.newest() = EvidenceAdvancedKey(HARNESS, this)

private fun EventHarness.newest(inspection: Inspection) = read(LiveValue(inspection.newest()))

private fun present(
    inspection: Inspection,
    sequence: Long,
) = LiveAnswer.Present(EvidenceAdvanced(HARNESS, inspection, sequence))
