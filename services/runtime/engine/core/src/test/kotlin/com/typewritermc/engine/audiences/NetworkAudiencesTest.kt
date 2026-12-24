package com.typewritermc.engine.audiences

import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.events.ChangedWatchedBoolean_startHandler
import com.typewritermc.engine.events.WatchedBooleanLiveShape
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.live.Beats
import com.typewritermc.engine.live.VigorWriter
import com.typewritermc.engine.live.onceTrue
import com.typewritermc.engine.live.vigorCodec
import com.typewritermc.engine.live.vigorFormulas
import com.typewritermc.engine.observation.LiveQuery
import com.typewritermc.engine.observation.Mirrored
import com.typewritermc.engine.observation.Observation
import com.typewritermc.engine.observation.Watch
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.pagedBook
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.protocol.transport.generated.ObservationsBucket
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.services.libs.communicator.testing.record
import com.typewritermc.stored.ChangedEventShape
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope

/** An audience is one for the whole network: each engine decides on its own players and reads the others' from theirs. */
val NetworkAudiencesTest by testSuite {
    test("a root considers everyone on the network by when their session began, whichever engine asks") {
        val sessions = testScope.sessions()
        val early = sessions.player()
        val late = sessions.player()
        val one = AudienceEngine.start(sessions, "engine-a")
        val two = AudienceEngine.start(sessions, "engine-b")
        listOf(one, two).forEach { it.publish(audience("first", FIRST, "reaction"), reaction(fireOnJoin = true)) }
        sessions.joined(two.engine.engine, early)
        sessions.store.advance(APART)
        sessions.joined(one.engine.engine, late)
        val watches = listOf(one, two).map { it.watch("first") }
        sessions.passes()

        watches.map { it.members().map { member -> member.protagonist to member.here } } shouldBe
            listOf(listOf(early.protagonist to false), listOf(early.protagonist to true))
        one.reached.runs.shouldBeEmpty()
        two.reached.runs shouldContainExactly listOf("entered" to early.protagonist)
    }

    test("every engine lists the same members in the same order, each with who is on it, only while someone reads them") {
        val sessions = testScope.sessions()
        val here = List(6) { sessions.player() }
        val there = List(6) { sessions.player() }
        val one = AudienceEngine.start(sessions, "engine-a", here.map { it.protagonist })
        val two = AudienceEngine.start(sessions, "engine-b", there.map { it.protagonist })
        val reader = AudienceEngine.start(sessions, "engine-c")
        val engines = listOf(one, two, reader)
        engines.forEach { it.publish(audience("weak", "vigor < 10")) }
        here.forEach { sessions.joined(one.engine.engine, it) }
        there.forEach { sessions.joined(two.engine.engine, it) }
        val watches = engines.map { it.watch("weak") }
        sessions.passes()
        engines.forEach { it.beats.beat() }
        sessions.passes()

        val (onOne, onTwo, onReader) = watches.map { it.members() }
        onReader.map { it.protagonist } shouldContainExactlyInAnyOrder (here + there).map { it.protagonist }
        onReader.none { it.here } shouldBe true
        onOne.map { it.copy(here = false) } shouldBe onReader
        onTwo.map { it.copy(here = false) } shouldBe onReader
        onReader.zipWithNext().all { (a, b) -> a.since <= b.since } shouldBe true
        onOne.filter { it.here }.map { it.protagonist } shouldContainExactlyInAnyOrder here.map { it.protagonist }
        onTwo.filter { it.here }.map { it.protagonist } shouldContainExactlyInAnyOrder there.map { it.protagonist }

        watches.forEach { it.close() }
        sessions.passes()
        listOf(one, two).map { it.beats.open } shouldBe listOf(false, false)
    }

    test("a player who moves is never in an audience twice, leaves none and keeps their place from the next") {
        val sessions = testScope.sessions()
        val alex = sessions.player()
        val blair = sessions.player()
        val old = AudienceEngine.start(sessions, "engine-a")
        val new = AudienceEngine.start(sessions, "engine-b")
        val reader = AudienceEngine.start(sessions, "engine-c")
        val engines = listOf(old, new, reader)
        engines.forEach {
            it.publish(audience("all", "considered.size > 0"), audience("first", FIRST, "reaction"), reaction(fireOnJoin = true))
        }
        sessions.joined(old.engine.engine, alex)
        sessions.store.advance(APART)
        sessions.joined(new.engine.engine, blair)
        val all = engines.map { it.watch("all") }
        val first = engines.map { it.watch("first") }
        sessions.passes()
        val before = first.last().members().single()
        before.protagonist shouldBe alex.protagonist
        val seen = mutableListOf<List<Protagonist>>()
        val seeing =
            (all + first).map { watch ->
                sessions.store.scope.launch(start = CoroutineStart.UNDISPATCHED) {
                    watch.state.collect { state ->
                        if (state is Observation.Present) {
                            seen +=
                                state.value.value.value
                                    .map { it.protagonist }
                        }
                    }
                }
            }

        sessions.joined(new.engine.engine, alex)
        old.engine.engine.online
            .quit(alex)
        sessions.passes()

        seen.filter { it.distinct().size < it.size }.shouldBeEmpty()
        all.forEach { watch ->
            watch.members().map { it.protagonist } shouldContainExactlyInAnyOrder
                listOf(alex, blair).map { it.protagonist }
        }
        first.map { watch -> watch.members().map { it.protagonist to it.here } } shouldBe
            listOf(false, true, false).map { listOf(alex.protagonist to it) }
        engines.flatMap { it.reached.names }.count { it == "left" } shouldBe 0
        engines.flatMap { it.reached.runs }.filter { it.second == blair.protagonist }.shouldBeEmpty()
        seeing.forEach { it.cancel() }
    }

    test("a child considers who is in its parent on any engine, by when they entered that") {
        val sessions = testScope.sessions()
        val alex = sessions.player()
        val blair = sessions.player()
        val one = AudienceEngine.start(sessions, "engine-a", listOf(alex.protagonist), level = 20.0)
        val two = AudienceEngine.start(sessions, "engine-b", listOf(blair.protagonist), level = 20.0)
        val engines = listOf(one, two)
        engines.forEach { it.publish(audience("weak", "vigor < 10", "first"), audience("first", FIRST)) }
        sessions.joined(one.engine.engine, alex)
        sessions.store.advance(APART)
        sessions.joined(two.engine.engine, blair)
        val watches = engines.map { it.watch("first") }
        sessions.passes()
        watches.forEach { it.members().shouldBeEmpty() }

        two.at(sessions, blair to 5.0)
        one.at(sessions, alex to 5.0)
        watches.forEach { watch -> watch.members().map { it.protagonist } shouldBe listOf(blair.protagonist) }

        two.at(sessions, blair to 20.0)
        watches.forEach { watch -> watch.members().map { it.protagonist } shouldBe listOf(alex.protagonist) }
    }

    test("a place is counted only for whom the engine they are on says the book applies to") {
        val sessions = testScope.sessions()
        val alex = sessions.player()
        val blair = sessions.player()
        val one = AudienceEngine.start(sessions, "engine-a", listOf(alex.protagonist), level = 20.0)
        val two = AudienceEngine.start(sessions, "engine-b", listOf(blair.protagonist), level = 5.0)
        val book = pagedBook("quests", Var.Computed(formula("vigor < 10")))
        listOf(one, two).forEach { it.publish(*book, audience("first", FIRST, page = "quests page")) }
        sessions.joined(one.engine.engine, alex)
        sessions.store.advance(APART)
        sessions.joined(two.engine.engine, blair)
        val watches = listOf(one, two).map { it.watch("first") }
        sessions.passes()
        listOf(one, two).forEach { it.beats.beat() }
        sessions.passes()

        watches.forEach { watch -> watch.members().map { it.protagonist } shouldBe listOf(blair.protagonist) }
    }

    test("one player who enters sends one row, not the others of the audience again") {
        val sessions = testScope.sessions()
        val players = List(3) { sessions.player() }
        val producer = AudienceEngine.start(sessions, "engine-a", players.drop(1).map { it.protagonist })
        val reader = AudienceEngine.start(sessions, "engine-b")
        listOf(producer, reader).forEach { it.publish(audience("weak", "vigor < 10")) }
        players.forEach { sessions.joined(producer.engine.engine, it) }
        reader.watch("weak").use { watch ->
            sessions.passes()
            producer.at(sessions)
            watch.members().size shouldBe 2
            val bucket = (sessions.messaging().buckets.open(ObservationsBucket.name(sessions.realm)) as KeyValueOpen.Opened).bucket
            val written = sessions.store.record(bucket, "mirror.>")
            sessions.store.settle()
            val before = written.seen.size

            producer.at(sessions, players.first() to 5.0)

            watch.members().size shouldBe 3
            written.seen.size - before shouldBe 1
            written.stop()
        }
    }

    test("a formula that reads every value of a type reads those of the whole network") {
        val sessions = testScope.sessions()
        val alex = sessions.player()
        val blair = sessions.player()
        val one = AudienceEngine.start(sessions, "engine-a", listOf(alex.protagonist))
        val two = AudienceEngine.start(sessions, "engine-b", listOf(blair.protagonist), level = 20.0)
        listOf(one, two).forEach {
            it.publish(audience("weak", "vigor < 10"), onceTrue("crowd", "inAudience.all.size == 2", next = "entered"))
        }
        sessions.joined(one.engine.engine, alex)
        sessions.joined(two.engine.engine, blair)
        sessions.passes()
        one.at(sessions)
        two.at(sessions)
        (one.reached.runs + two.reached.runs).shouldBeEmpty()

        two.at(sessions, blair to 5.0)

        one.reached.runs shouldContainExactly listOf("entered" to alex.protagonist)
        two.reached.runs shouldContainExactly listOf("entered" to blair.protagonist)
    }

    test("a value about nobody is each engine's own, so who is here never comes from another one") {
        val sessions = testScope.sessions()
        val alex = sessions.player()
        val one = AudienceEngine.start(sessions, "engine-a")
        val two = AudienceEngine.start(sessions, "engine-b")
        listOf(one, two).forEach { it.publish(audience("all", "considered.size > 0")) }
        sessions.joined(one.engine.engine, alex)
        val every = LiveQuery<Members>(MembersLiveShape().declaration)
        val watches = listOf(one, two).map { it.engine.observation.watch(every) }
        sessions.passes()

        watches.map { watch ->
            (watch.state.value as Observation.Present).value.map { (value, producer) -> producer.value to value.value.map { it.here } }
        } shouldBe listOf(listOf("engine-a" to listOf(true)), listOf("engine-b" to listOf(false)))
    }
}

/** The same through a real nats-server, where writes, watches and expiry are not the test's to order. */
val NetworkAudiencesOnNatsTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("WATCH-3 a player who moves between two engines keeps the one place of an audience every engine reads") {
        SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER).use { sessions ->
            sessions.createBucket()
            val alex = sessions.player()
            val blair = sessions.player()
            val old = AudienceEngine.start(sessions, "engine-a")
            val new = AudienceEngine.start(sessions, "engine-b")
            val reader = AudienceEngine.start(sessions, "engine-c")
            val engines = listOf(old, new, reader)
            engines.forEach { it.publish(audience("first", FIRST, "reaction"), reaction(fireOnJoin = true)) }
            sessions.joined(old.engine.engine, alex)
            val watches = engines.map { it.watch("first") }
            sessions.store.eventually { watches.all { it.inside() == listOf(alex.protagonist to (it === watches[0])) } }
            sessions.joined(new.engine.engine, blair)

            sessions.joined(new.engine.engine, alex)
            old.engine.engine.online
                .quit(alex)

            sessions.store.eventually { watches.all { it.inside() == listOf(alex.protagonist to (it === watches[1])) } }
            engines.flatMap { it.reached.names }.count { it == "left" } shouldBe 0
            engines.flatMap { it.reached.runs }.filter { it.second == blair.protagonist }.shouldBeEmpty()
            watches.forEach { it.close() }
            engines.forEach { it.engine.close() }
        }
    }
}

/** Holds whoever has been here longest. */
private const val FIRST = "considered.take(1).any { it.protagonist == protagonist }"

/** Longer than two sessions must be apart to tell which is older. */
private val APART = SessionHarness.DEMAND_GRACE

private suspend fun TestScope.sessions(): SessionHarness = SessionHarness(KeyValueStore.Memory(this)).apply { createBucket() }

/** Lets every row reach every engine and ended demand close. */
private suspend fun SessionHarness.passes() = store.advance(SessionHarness.DEMAND_GRACE * 2)

private typealias MembersWatch = Watch<Observation<Mirrored<Members>>>

private fun MembersWatch.members(): List<AudienceMember> = (state.value as Observation.Present).value.value.value

private fun MembersWatch.inside(): List<Pair<Protagonist, Boolean>>? =
    (state.value as? Observation.Present)
        ?.value
        ?.value
        ?.value
        ?.map { it.protagonist to it.here }

/** An engine with audiences over a vigor, whose players have [writer]'s levels. */
private class AudienceEngine(
    val engine: DeliveryEngine,
    val beats: Beats,
    val writer: VigorWriter,
    val reached: StepsReached,
) {
    fun publish(vararg resources: PublishedResource) =
        engine.runtime.publish(
            FormulaPublication(
                *resources,
                saidEntry("entered", Var.Value(false)),
                saidEntry("left", Var.Value(false)),
            ).content(vigorFormulas),
        )

    fun watch(audience: String): MembersWatch = engine.observation.watch(MembersKey(ResourceIdentity(ResourceId(audience))))

    suspend fun at(
        sessions: SessionHarness,
        vararg vigor: Pair<Session, Double>,
    ) {
        writer.levels += vigor.map { (session, level) -> session.protagonist to level }
        beats.beat()
        sessions.passes()
    }

    companion object {
        suspend fun start(
            sessions: SessionHarness,
            id: String,
            players: List<Protagonist> = emptyList(),
            level: Double = 5.0,
        ): AudienceEngine {
            val beats = Beats()
            val writer = VigorWriter(*players.map { it to level }.toTypedArray())
            val reached = StepsReached()
            val parts =
                audienceParts(beats, writer, reached).toList() +
                    listOf(
                        AudienceRosters(),
                        MembersLiveShape(),
                        WatchedBooleanLiveShape(),
                        ChangedWatchedBoolean_startHandler(),
                        ChangedEventShape(),
                    )
            val engine = DeliveryEngine.start(sessions, id, parts = parts, hears = emptySet(), codec = vigorCodec)
            return AudienceEngine(engine, beats, writer, reached)
        }
    }
}
