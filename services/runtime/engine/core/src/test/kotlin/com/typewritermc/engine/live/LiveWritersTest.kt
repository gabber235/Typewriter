package com.typewritermc.engine.live

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.PublishedEntry
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.LivePlayers
import com.typewritermc.engine.events.testing.TestChat
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.session.PresenceChange
import com.typewritermc.engine.stored.PlaytestContent
import com.typewritermc.engine.stored.PlaytestContentStoredShape
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.StepEntry
import com.typewritermc.engine.values.testing.book
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.Param
import com.typewritermc.events.ProtagonistJoined
import com.typewritermc.events.ProtagonistJoinedEventShape
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleLinkException
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.SessionArrived
import com.typewritermc.events.SessionArrivedEventShape
import com.typewritermc.events.Source
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.LiveAnswer
import com.typewritermc.stored.AddedEventShape
import com.typewritermc.stored.Because
import com.typewritermc.stored.Changed
import com.typewritermc.stored.ChangedEventShape
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.RemovedEventShape
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.coroutines.CancellationException
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.KClass
import kotlin.reflect.typeOf

/** What a subscribed writer runs on, as a tick interval is. */
private data object EveryPulse

private data class Pulse(
    override val subscription: EveryPulse,
) : SubscribedEvent<EveryPulse>

/** Something that happens for one entry, as the tick of an interval does. */
private data class Shown(
    override val subscription: StepEntry,
    override val resource: ResourceIdentity<Entry>?,
) : SubscribedEvent<StepEntry>

/** How often each writer runs, for which keys, and what one that fails does to the rest. */
val LiveWritersTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")
    val identity = Param.Identity(typeOf<Protagonist>())

    test("two different events for one key run its writer once with the last, and each other key keeps its own") {
        val struck = plainSource(Struck::class)
        val ran = CopyOnWriteArrayList<Struck>()
        val writer =
            WriterOf(VigorShape(), Struck::class) { event, _ ->
                ran += event
                Vigor(event.protagonist, event.left)
            }
        EventHarness(struck, StruckShape(), writer, VigorShape(), held = setOf(alex, sam)).use { events ->
            events.observe(LiveValue(vigorKey(alex)))
            events.observe(LiveValue(vigorKey(sam)))
            events.tick()

            struck.fire(Struck(alex, 9.0))
            struck.fire(Struck(sam, 7.0))
            struck.fire(Struck(alex, 4.0))
            events.tick()

            ran.toList().sortedBy { it.left } shouldContainExactly listOf(Struck(alex, 4.0), Struck(sam, 7.0))
            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 4.0))
            events.read(LiveValue(vigorKey(sam))) shouldBe LiveAnswer.Present(Vigor(sam, 7.0))
        }
    }

    test("the last event decides between two writers of one value") {
        val beats = Beats()
        val struck = plainSource(Struck::class)
        val hits = WriterOf(VigorShape(), Struck::class) { event, _ -> Vigor(event.protagonist, event.left) }
        EventHarness(beats, struck, StruckShape(), VigorWriter(alex to 20.0), hits, VigorShape()).use { events ->
            events.observe(LiveValue(vigorKey(alex)))
            events.tick()

            beats.beat()
            struck.fire(Struck(alex, 4.0))
            events.tick()
            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 4.0))

            struck.fire(Struck(alex, 2.0))
            beats.beat()
            events.tick()
            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 20.0))
        }
    }

    test("no value for one key of a player leaves the other keys of that player alone") {
        val crossed = plainSource(Crossed::class)
        val writer =
            WriterOf(StandingShape(), Crossed::class) { event, _ ->
                if (event.inside) Standing(event.protagonist, event.place) else null
            }
        val arena = ResourceIdentity<Entry>(ResourceId("arena"))
        val spawn = ResourceIdentity<Entry>(ResourceId("spawn"))
        EventHarness(crossed, CrossedShape(), writer, StandingShape()).use { events ->
            events.observe(LiveValue(standingKey(alex, arena)))
            events.observe(LiveValue(standingKey(alex, spawn)))
            events.tick()
            crossed.fire(Crossed(alex, arena, inside = true))
            crossed.fire(Crossed(alex, spawn, inside = true))
            events.tick()

            crossed.fire(Crossed(alex, arena, inside = false))
            events.tick()

            events.read(LiveValue(standingKey(alex, arena))) shouldBe LiveAnswer.Absent(Because.Value)
            events.read(LiveValue(standingKey(alex, spawn))) shouldBe LiveAnswer.Present(Standing(alex, spawn))
        }
    }

    for (failure in listOf<Throwable>(IllegalStateException("broken"), NoSuchMethodError("built against another API"))) {
        test("a writer that fails with ${failure::class.simpleName} keeps no other value from being written") {
            val beats = Beats()
            val broken = WriterOf(StandingShape(), Beat::class, identity) { _, _ -> throw failure }
            val writer = VigorWriter(alex to 20.0)
            val arena = ResourceIdentity<Entry>(ResourceId("arena"))
            EventHarness(beats, broken, writer, StandingShape(), VigorShape()).use { events ->
                events.observe(LiveValue(standingKey(alex, arena)))
                events.observe(LiveValue(vigorKey(alex)))
                events.tick()
                writer.levels[alex] = 6.0
                beats.beat()
                events.tick()

                events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 6.0))
            }
        }
    }

    test("a cancelled writer is reported as cancelled, after every other value was written") {
        val beats = Beats()
        val cancelled = WriterOf(StandingShape(), Beat::class, identity) { _, _ -> throw CancellationException("stopped") }
        val arena = ResourceIdentity<Entry>(ResourceId("arena"))
        EventHarness(beats, cancelled, VigorWriter(alex to 20.0), StandingShape(), VigorShape()).use { events ->
            events.observe(LiveValue(standingKey(alex, arena)))
            events.observe(LiveValue(vigorKey(alex)))

            shouldThrow<CancellationException> { events.tick() }
            events.settled()

            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 20.0))
        }
    }

    test("a writer whose input is not known yet writes nothing, and never that there is no value") {
        val beats = Beats()
        var known: RuleAnswer<Any?> = RuleAnswer.Pending
        val strength =
            object : RuleProvider {
                override val id = "test.strength"
                override val inputs = emptyList<RuleInput>()
                override val result = typeOf<Double>()

                override fun peek(values: List<Any?>) = known

                override suspend fun resolve(values: List<Any?>): Any = error("A writer never waits")
            }
        val writer =
            WriterOf(VigorShape(), Beat::class, identity, Param.Value("strength", typeOf<Double>())) { _, values ->
                Vigor(values[0] as Protagonist, values[1] as Double)
            }
        EventHarness(beats, strength, writer, VigorShape()).use { events ->
            events.observe(LiveValue(vigorKey(alex)))
            events.tick()
            shouldThrow<NotLoaded> { events.read(LiveValue(vigorKey(alex))) }

            known = RuleAnswer.Ready(12.0)
            events.tick()
            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 12.0))
        }
    }

    test("a writer gets the subscription of its event, also before the first one came") {
        val pulses =
            object : Source<Pulse, EveryPulse> by TestSource(Pulse::class, EveryPulse::class) {
                override fun first(
                    subscription: EveryPulse,
                    resource: ResourceIdentity<Entry>?,
                ) = Pulse(subscription)
            }
        val seen = CopyOnWriteArrayList<Any?>()
        val writer =
            WriterOf(
                VigorShape(),
                Pulse::class,
                identity,
                Param.Subscription(EveryPulse::class),
                subscription = HandlerSubscription.Object(EveryPulse),
            ) { _, values ->
                seen += values[1]
                Vigor(values[0] as Protagonist, 20.0)
            }
        EventHarness(pulses, writer, VigorShape()).use { events ->
            events.observe(LiveValue(vigorKey(alex)))
            events.tick()
            events.emit(Pulse(EveryPulse))
            repeat(2) { events.tick() }

            seen.toList() shouldContainExactly listOf(EveryPulse, EveryPulse)
        }
    }

    fun board(x: Int) = StepEntry(Ref(ResourceId("sequence")), "board", GraphPlacement(x = x))

    /** A value that is where its entry stands, which [shown] tells of, when the entry moves to 3 just after it was shown. */
    suspend fun whileMoved(check: (LiveAnswer<Vigor>, TestSource<Shown, StepEntry>) -> Unit) {
        val shown = TestSource(Shown::class, StepEntry::class)
        val writer =
            WriterOf(
                VigorShape(),
                Shown::class,
                identity,
                Param.Subscription(StepEntry::class),
                subscription = HandlerSubscription.Entries(StepEntry::class),
            ) { _, values -> Vigor(values[0] as Protagonist, (values[1] as StepEntry).placement.x.toDouble()) }
        val id = ResourceIdentity<StepEntry>(ResourceId("board"))
        EventHarness(shown, writer, VigorShape()).use { events ->
            events.publish(PublishedEntry(id, board(x = 0), 0))
            events.observe(LiveValue(vigorKey(alex)))
            events.tick()
            shown.fire(Shown(board(x = 0), id))
            events.publish(PublishedEntry(id, board(x = 3), 0))
            repeat(2) { events.tick() }
            check(events.read(LiveValue(vigorKey(alex))), shown)
        }
    }

    test("the source of a value written per entry goes on with the same key when that entry is moved") {
        whileMoved { _, shown ->
            shown.changes.map { (opened, closed) -> opened.values.map { it.placement.x } to closed } shouldBe
                listOf(listOf(0) to emptySet(), listOf(3) to emptySet())
        }
    }

    test("a value written per entry reads that entry as it is after a publication, also for what happened just before") {
        whileMoved { value, _ -> value shouldBe LiveAnswer.Present(Vigor(alex, 3.0)) }
    }

    for ((name, writer) in listOf(
        "SessionArrived" to WriterOf(VigorShape(), SessionArrived::class) { event, _ -> Vigor(event.session.protagonist, 1.0) },
        "ProtagonistJoined" to WriterOf(VigorShape(), ProtagonistJoined::class) { event, _ -> Vigor(event.protagonist, 1.0) },
    )) {
        test("a writer on $name, which the engine raises itself, hears the join that made its value wanted") {
            val told = VigorTold()
            val shapes = arrayOf(AddedEventShape(), RemovedEventShape(), SessionArrivedEventShape(), ProtagonistJoinedEventShape())
            EventHarness(writer, VigorShape(), *told.handlers, *shapes, held = emptySet()).use { events ->
                events.join(alex)
                events.settled()
                if (name == "ProtagonistJoined") events.report(PresenceChange.Opened(alex), PresenceChange.Caught(alex))
                repeat(4) { events.tick() }

                told.lines shouldContainExactly listOf("added 1.0 by Tracking")
            }
        }
    }

    test("a writer on a stored value's change is served by the source its handlers are served by") {
        val shape = PlaytestContentStoredShape()
        val stored = StoredSubscription((shape.declaration as Declaration.Declared).type)

        @Suppress("UNCHECKED_CAST")
        val writer =
            WriterOf(
                VigorShape(),
                Changed::class as KClass<Changed<PlaytestContent>>,
                subscription = HandlerSubscription.Object(stored),
            ) { event, _ -> Vigor(event.new.player, 3.0) }
        val codec = FormulaPublication(book("tales", Var.Value(true))).content().values.let { StoredCodec(it.catalog, it.bindings) }
        EventHarness(writer, VigorShape(), shape, ChangedEventShape(), stored = codec).use { events ->
            events.observe(LiveValue(vigorKey(alex)))
            shouldThrow<NotLoaded> { events.read(LiveValue(vigorKey(alex))) }
            events.tick()
            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Absent(Because.Tracking)

            events.emit(Changed(stored, alex, PlaytestContent(alex, "first"), PlaytestContent(alex, "second")))
            repeat(2) { events.tick() }

            events.read(LiveValue(vigorKey(alex))) shouldBe LiveAnswer.Present(Vigor(alex, 3.0))
        }
    }

    test("a writer cannot reach something that acts on the game through a provider") {
        val writer = WriterOf(VigorShape(), Beat::class, identity, Param.Value("chat", typeOf<TestChat>())) { _, _ -> null }

        shouldThrow<RuleLinkException> { EventHarness(Beats(), LivePlayers(alex), writer, VigorShape()) }
            .message
            .orEmpty() shouldContain "test.chat"
    }

    test("a writer cannot reach another live value through a provider") {
        val echo =
            object : RuleProvider {
                override val id = "test.echo"
                override val inputs = listOf(RuleInput("vigor", typeOf<Vigor>()))
                override val result = typeOf<Int>()

                override suspend fun resolve(values: List<Any?>): Any = 1
            }
        val writer = WriterOf(StandingShape(), Beat::class, identity, Param.Value("echo", typeOf<Int>())) { _, _ -> null }

        shouldThrow<RuleLinkException> { EventHarness(Beats(), echo, writer, VigorShape(), StandingShape()) }
            .message
            .orEmpty() shouldContain "derive"
    }
}
