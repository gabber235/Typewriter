package com.typewritermc.engine.observation

import com.typewritermc.elements.Entry
import com.typewritermc.engine.audiences.AudienceEntry
import com.typewritermc.engine.audiences.InAudience
import com.typewritermc.engine.audiences.InAudienceLiveShape
import com.typewritermc.engine.audiences.audience
import com.typewritermc.engine.audiences.audienceParts
import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.testing.LostReply
import com.typewritermc.engine.delivery.testing.shared
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestSource
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.live.Beats
import com.typewritermc.engine.live.ComputedStanding
import com.typewritermc.engine.live.ComputedVigor
import com.typewritermc.engine.live.StandingShape
import com.typewritermc.engine.live.Vigor
import com.typewritermc.engine.live.VigorShape
import com.typewritermc.engine.live.VigorWriter
import com.typewritermc.engine.live.standingKey
import com.typewritermc.engine.live.vigorCodec
import com.typewritermc.engine.live.vigorFormulas
import com.typewritermc.engine.live.vigorKey
import com.typewritermc.engine.session.testing.HarnessEngine
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.Announced
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.instant
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.Candidate
import com.typewritermc.events.EventKey
import com.typewritermc.events.EventShape
import com.typewritermc.events.Param
import com.typewritermc.events.Source
import com.typewritermc.events.ruleType
import com.typewritermc.formula.Var
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.generated.EngineObserveAddress
import com.typewritermc.protocol.transport.generated.ObservationsBucket
import com.typewritermc.protocol.transport.generated.engineObserve
import com.typewritermc.services.libs.communicator.kv.KeyValueOpen
import com.typewritermc.services.libs.communicator.kv.KeyValueRead
import com.typewritermc.services.libs.communicator.kv.KeyValueWrite
import com.typewritermc.services.libs.communicator.kv.LeaseChange
import com.typewritermc.services.libs.communicator.kv.LeaseEntry
import com.typewritermc.services.libs.communicator.kv.LeaseState
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.services.libs.communicator.testing.Seen
import com.typewritermc.services.libs.communicator.testing.record
import com.typewritermc.stored.Because
import com.typewritermc.stored.StoredCodec
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.longs.shouldBeGreaterThan
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import skirout.editor.v1.type_catalog.PublicationId
import skirout.editor.v1.watch.ContentReport
import skirout.editor.v1.watch.InterestRow
import skirout.editor.v1.watch.ObservationRow
import skirout.editor.v1.watch.ObserveOccurrencesRequest
import skirout.editor.v1.watch.ObserveOccurrencesResponse
import skirout.editor.v1.watch.ObserveRefusal
import skirout.editor.v1.watch.ObservedOccurrence
import skirout.editor.v1.watch.Watched
import skirout.editor.v1.watch.WatchedEvent
import skirout.editor.v1.watch.WatchedKey
import skirout.editor.v1.watch.WatchedValue
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import skirout.kernel.v1.session_id.EngineId as WireEngineId

/** What one engine observes of another, on virtual time over buckets and a broker in memory. */
val RemoteObservationTest by testSuite {
    test("OBSERVE-1 a watched value is absent until its producer writes one, and dates from the session however often it is asked") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val writer = VigorWriter()
        val producer = Vigors(sessions, "engine-a", writer)
        val reader = sessions.reader("engine-b")
        val watch = reader.observation.watch(vigorKey(session.protagonist))
        watch.state.value shouldBe Observation.Loading
        sessions.passes()
        watch.state.value shouldBe Observation.Unavailable(Observation.Reason.NO_PRODUCER)

        sessions.joined(producer.engine.engine, session)
        sessions.passes()
        watch.state.value shouldBe Observation.Absent(Because.Value)
        writer.levels[session.protagonist] = 3.0
        producer.beats.beat()
        sessions.passes()

        val first = watch.state.value.present()
        first.value shouldBe Vigor(session.protagonist, 3.0)
        first.producer shouldBe EngineId("engine-a")
        watch.close()
        sessions.passes()
        producer.beats.open shouldBe false
        reader.observation.watch(vigorKey(session.protagonist)).use { again ->
            sessions.passes()
            producer.beats.beat()
            sessions.passes()
            again.state.value.present() shouldBe first
        }
    }

    test("OBSERVE-2 what the engine a player left said of them is never shown for the engine they are on") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val old = Vigors(sessions, "engine-a", VigorWriter(session.protagonist to 1.0))
        val new = sessions.reader("engine-c")
        val reader = sessions.reader("engine-b")
        sessions.joined(old.engine.engine, session)
        reader.observation.watch(vigorKey(session.protagonist)).use { watch ->
            sessions.passes()
            old.beats.beat()
            sessions.passes()
            watch.state.value
                .present()
                .value.value shouldBe 1.0

            sessions.joined(new.engine, session)
            old.engine.engine.online
                .quit(session)
            old.beats.beat()
            sessions.passes()

            watch.state.value shouldBe Observation.Unavailable(Observation.Reason.NO_PRODUCER)
        }
    }

    test("OBSERVE-3 an engine that stops without a word is no producer once its alive row expired") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val producer = Vigors(sessions, "engine-a", VigorWriter(session.protagonist to 1.0))
        val reader = sessions.reader("engine-b")
        sessions.joined(producer.engine.engine, session)
        reader.observation.watch(vigorKey(session.protagonist)).use { watch ->
            sessions.passes()
            producer.beats.beat()
            sessions.passes()
            watch.state.value
                .present()
                .value.value shouldBe 1.0

            producer.engine.observation.close()
            sessions.store.advance(DeliveryEngine.OBSERVATION.alive.ttl * 2)

            (watch.state.value is Observation.Present) shouldBe false
            reader.observation.engines.value.keys shouldBe setOf(EngineId("engine-b"))
        }
    }

    test("OBSERVE-4 every value of a type comes from all engines at once, the oldest first and the same on each reader") {
        val sessions = testScope.sessions()
        val early = sessions.player()
        val late = sessions.player()
        val one = Vigors(sessions, "engine-a", VigorWriter(late.protagonist to 2.0))
        val two = Vigors(sessions, "engine-c", VigorWriter(early.protagonist to 1.0))
        val readers = listOf(sessions.reader("engine-b"), sessions.reader("engine-d"))
        sessions.joined(two.engine.engine, early)
        sessions.store.advance(OLDER)
        sessions.joined(one.engine.engine, late)
        val watches = readers.map { it.observation.watch(LiveQuery<Vigor>(VigorShape().declaration)) }
        sessions.passes()
        listOf(one, two).forEach { it.beats.beat() }
        sessions.passes()

        watches.forEach { watch ->
            watch.state.value
                .present()
                .map { it.value.value to it.producer.value } shouldBe
                listOf(1.0 to "engine-c", 2.0 to "engine-a")
        }
        two.engine.engine.online
            .quit(early)
        sessions.passes()
        watches.forEach { watch ->
            watch.state.value
                .present()
                .map { it.value.value } shouldBe listOf(2.0)
        }
        watches.forEach { it.close() }
        sessions.passes()
        one.beats.open shouldBe false
    }

    test("OBSERVE-5 a value with no form outside its engine is told apart from no value") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val producer = Vigors(sessions, "engine-a", VigorWriter(session.protagonist to 1.0), DeliveryEngine.CODEC)
        val reader = sessions.reader("engine-b")
        sessions.joined(producer.engine.engine, session)
        reader.observation.watch(vigorKey(session.protagonist)).use { watch ->
            sessions.passes()
            producer.beats.beat()
            sessions.passes()
            watch.state.value shouldBe Observation.Unavailable(Observation.Reason.NOT_PORTABLE)
        }
    }

    test("OBSERVE-6 an event watch is present once the source knows it, gets each occurrence once, and after closing none") {
        val sessions = testScope.sessions()
        val story = Talking(sessions, lost = 1)
        val watch = story.reader.observation.watchElsewhere(Said::class, story.player)
        story.chat.open shouldBe false
        watch.state.value shouldBe Observation.Loading
        sessions.passes()
        watch.state.value shouldBe Observation.Present(Unit)
        val heard = mutableListOf<Observed<Said>>()
        val reading = sessions.store.scope.launch(start = CoroutineStart.UNDISPATCHED) { watch.occurrences.collect { heard += it } }

        repeat(2) { story.chat.fire(Said(story.player, "same")) }
        sessions.store.advance(LOST_REPLY)

        heard.map { it.event.message } shouldBe listOf("same", "same")
        heard.distinctBy { it.occurrence }.size shouldBe 2
        heard.map { it.source }.distinct() shouldBe listOf(EngineId("engine-a"))
        watch.close()
        story.chat.fire(Said(story.player, "late"))
        sessions.passes()
        heard.size shouldBe 2
        reading.isCompleted shouldBe true
        story.chat.open shouldBe false
    }

    test("OBSERVE-7 an occurrence that waited for its reader is not given once the watch closed") {
        val sessions = testScope.sessions()
        val story = Talking(sessions)
        val watch = story.reader.observation.watchElsewhere(Said::class, story.player)
        sessions.passes()
        story.chat.fire(Said(story.player, "waiting"))
        sessions.passes()

        watch.close()

        watch.occurrences.toList() shouldBe emptyList()
    }

    test("OBSERVE-8 an occurrence for a closed watch does not reach the next watch of the same event") {
        val sessions = testScope.sessions()
        val story = Talking(sessions)
        story.reader.observation
            .watchElsewhere(Said::class, story.player)
            .use { sessions.passes() }
        val next = story.reader.observation.watchElsewhere(Said::class, story.player)
        // The source raises it before it can know the next watch.
        story.chat.fire(Said(story.player, "early"))
        sessions.passes()
        next.state.value shouldBe Observation.Present(Unit)
        story.chat.fire(Said(story.player, "now"))
        sessions.passes()

        val heard = mutableListOf<String>()
        val reading =
            sessions.store.scope.launch(start = CoroutineStart.UNDISPATCHED) {
                next.occurrences.collect {
                    heard +=
                        it.event.message
                }
            }
        sessions.store.settle()
        heard shouldBe listOf("now")
        next.close()
        reading.cancel()
    }

    test("OBSERVE-9 a service cannot send occurrences as the engine of another service") {
        val sessions = testScope.sessions()
        val story = Talking(sessions)
        val watch = story.reader.observation.watchElsewhere(Said::class, story.player)
        sessions.passes()
        val source = story.source.engine
        val forged =
            ObserveOccurrencesRequest(
                source = WireEngineId(value = source.id.value),
                sourceActivation = source.activation,
                activation = story.reader.engine.activation,
                first = 100,
                occurrences =
                    listOf(
                        ObservedOccurrence(
                            occurrence = "forged",
                            watched = WatchedEvent(event = Said::class.java.name, subject = vigorCodec.encode(story.player)),
                            watches = listOf(watch.id),
                            claims =
                                source.keeper.claims
                                    .mapValues { it.value.id }
                                    .toWire(),
                            origin = null,
                            event = vigorCodec.encode(Said(story.player, "forged")),
                        ),
                    ),
            )

        sessions.observe("service-other", forged) shouldBe ObserveOccurrencesResponse.RefusedErrorWrapper(ObserveRefusal.UNKNOWN_SOURCE)
        sessions.observe(DeliveryEngine.serviceOf(source.id.value), forged) shouldBe ObserveOccurrencesResponse.TAKEN

        watch.close()
    }

    test("OBSERVE-11 an answer written under another service than the engine's own is never shown") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val producer = Vigors(sessions, "engine-a", VigorWriter(session.protagonist to 1.0))
        val reader = sessions.reader("engine-b")
        sessions.joined(producer.engine.engine, session)
        reader.observation.watch(vigorKey(session.protagonist)).use { watch ->
            sessions.passes()
            producer.beats.beat()
            sessions.passes()

            val run = producer.engine.engine
            val claims = run.keeper.claims.mapValues { it.value.id }
            listOf("a-service", "z-service").forEach { service -> sessions.forge(service, run, Vigor(session.protagonist, 99.0), claims) }
            sessions.passes()

            watch.state.value
                .present()
                .value.value shouldBe 1.0
        }
    }

    test("OBSERVE-12 a restarted engine answers for itself, whatever its earlier run left, releases late or lets expire") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val old = Vigors(sessions, "engine-a", VigorWriter(session.protagonist to 1.0))
        val reader = sessions.reader("engine-b")
        sessions.joined(old.engine.engine, session)
        reader.observation.watch(vigorKey(session.protagonist)).use { watch ->
            sessions.passes()
            old.beats.beat()
            sessions.passes()
            watch.state.value
                .present()
                .value.value shouldBe 1.0

            old.engine.engine.keeper
                .close()
            val new = Vigors(sessions, "engine-a", VigorWriter(session.protagonist to 2.0))
            new.engine.engine.online
                .join(session)
            sessions.passes()
            new.beats.beat()
            sessions.passes()
            watch.state.value
                .present()
                .value.value shouldBe 2.0

            old.engine.quiesce()
            sessions.passes()
            watch.state.value
                .present()
                .value.value shouldBe 2.0
            old.engine.close()
            sessions.store.advance(DeliveryEngine.OBSERVATION.rows.ttl * 2)
            watch.state.value
                .present()
                .value.value shouldBe 2.0
            reader.observation.engines.value.keys shouldBe setOf(EngineId("engine-a"), EngineId("engine-b"))
        }
    }

    test("OBSERVE-13 who is in an audience is read from the engine they are on, by one entry, by all and by player and entry") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val beats = Beats()
        val writer = VigorWriter(session.protagonist to 20.0)
        val parts = audienceParts(beats, writer, StepsReached()).toList()
        val producer = DeliveryEngine.start(sessions, "engine-a", parts = parts, hears = emptySet(), codec = vigorCodec)
        producer.runtime.publish(
            FormulaPublication(audience("weak", "vigor < 10"), audience("strong", "vigor > 100")).content(vigorFormulas),
        )
        val shape = InAudienceLiveShape()
        val reader = DeliveryEngine.start(sessions, "engine-b", parts = listOf(shape), hears = emptySet(), codec = vigorCodec)
        sessions.joined(producer.engine, session)
        val weak = ResourceIdentity<AudienceEntry>(ResourceId("weak"))
        val inside = InAudience(session.protagonist, weak)
        val lists =
            listOf(
                reader.observation.watch(LiveQuery<InAudience>(shape.declaration, mapOf("node" to weak))),
                reader.observation.watch(LiveQuery<InAudience>(shape.declaration)),
            )
        val one = reader.observation.watch(shape.key(inside))
        sessions.passes()
        beats.beat()
        sessions.passes()
        lists.forEach { it.state.value.present() shouldBe emptyList() }
        one.state.value shouldBe Observation.Absent(Because.Value)

        writer.levels[session.protagonist] = 5.0
        beats.beat()
        sessions.passes()

        lists.forEach { list ->
            list.state.value
                .present()
                .map { it.value } shouldBe listOf(inside)
        }
        one.state.value
            .present()
            .value shouldBe inside
        (lists + one).forEach { it.close() }
        sessions.passes()
        beats.open shouldBe false
    }

    test("OBSERVE-25 an audience that reads the clock lets a player in and out for a watching engine as time passes, until it stops") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val parts = audienceParts(Beats(), VigorWriter(), StepsReached()).toList()
        val producer = DeliveryEngine.start(sessions, "engine-a", parts = parts, hears = emptySet(), codec = vigorCodec)
        val opening = sessions.store.clock().evaluationTime() + 20.seconds
        producer.runtime.publish(
            FormulaPublication(
                definition("opening", instant, Var.Value(opening)),
                definition("closing", instant, Var.Value(opening + 10.seconds)),
                audience("evening", "now >= opening && now < closing", names = arrayOf("opening", "closing")),
            ).content(vigorFormulas),
        )
        val shape = InAudienceLiveShape()
        val reader = DeliveryEngine.start(sessions, "engine-b", parts = listOf(shape), hears = emptySet(), codec = vigorCodec)
        sessions.joined(producer.engine, session)
        val inside = InAudience(session.protagonist, ResourceIdentity<AudienceEntry>(ResourceId("evening")))

        /** How far the producer's graph moves in ten seconds: with each second while its clock is read, else only to expire demand. */
        suspend fun moves(): Long {
            val before = producer.runtime.graph.revision
            sessions.store.advance(10.seconds)
            return producer.runtime.graph.revision - before
        }
        sessions.passes()
        val unwatched = moves()

        val watch = reader.observation.watch(shape.key(inside))
        sessions.passes()
        watch.state.value shouldBe Observation.Absent(Because.Value)

        // From here on only time passes.
        sessions.store.advance(10.seconds)
        watch.state.value
            .present()
            .value shouldBe inside
        sessions.store.advance(10.seconds)
        watch.state.value shouldBe Observation.Absent(Because.Value)

        moves() shouldBeGreaterThan unwatched
        watch.close()
        sessions.passes()
        sessions.mirrorsBy(producer) shouldBe 0
        moves() shouldBe unwatched
    }

    test("OBSERVE-14 a rule hears what a remote source raises from the moment that source opened for it") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val chat = plainSource(Said::class)
        val source = DeliveryEngine.start(sessions, "engine-a", parts = listOf(chat, shared(Said::class)), hears = emptySet())
        val reader = DeliveryEngine.start(sessions, "engine-b", parts = listOf(shared(Said::class)), hears = setOf(Said::class))
        sessions.joined(source.engine, session)
        sessions.joined(reader.engine, Session(session.protagonist, SessionId("panel")))
        repeat(1000) { if (!chat.open) sessions.store.advance(5.milliseconds) }
        chat.open shouldBe true

        chat.fire(Said(session.protagonist, "at once"))
        sessions.passes()

        reader.heard shouldBe listOf("at once")
        source.heard shouldBe emptyList()
    }

    test("a rule tells the server an event happened on from the one it runs on") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val chat = plainSource(Said::class)
        val happenedHere = mutableMapOf<String, Boolean>()

        fun rule(engine: String) =
            after(Said::class, Param.Candidate(EventEntry::class.ruleType(), ofEvent = true)) { _, values ->
                @Suppress("UNCHECKED_CAST")
                val candidate = values.single() as Candidate<EventEntry<Said>>
                happenedHere[engine] = candidate.condition()
            }
        val source =
            DeliveryEngine.start(sessions, "engine-a", parts = listOf(chat, shared(Said::class), rule("engine-a")), hears = emptySet())
        val reader = DeliveryEngine.start(sessions, "engine-b", parts = listOf(shared(Said::class), rule("engine-b")), hears = emptySet())
        val content = FormulaPublication(saidEntry("start", Var.Computed(formula("event.engine == engine")))).content()
        listOf(source, reader).forEach { it.runtime.publish(content) }
        sessions.joined(source.engine, session)
        sessions.joined(reader.engine, Session(session.protagonist, SessionId("panel")))
        sessions.passes()

        chat.fire(Said(session.protagonist, "hello"))
        sessions.passes()

        happenedHere shouldBe mapOf("engine-a" to true, "engine-b" to false)
    }

    test("OBSERVE-15 a value the next engine produces after a move still dates from the player's session") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val old = Vigors(sessions, "engine-a", VigorWriter(session.protagonist to 1.0))
        val new = Vigors(sessions, "engine-c", VigorWriter(session.protagonist to 2.0))
        val reader = sessions.reader("engine-b")
        sessions.joined(old.engine.engine, session)
        reader.observation.watch(LiveQuery<Vigor>(VigorShape().declaration)).use { watch ->
            sessions.passes()
            old.beats.beat()
            sessions.passes()
            val before =
                watch.state.value
                    .present()
                    .single()

            sessions.joined(new.engine.engine, session)
            old.engine.engine.online
                .quit(session)
            sessions.passes()
            new.beats.beat()
            sessions.passes()

            val after =
                watch.state.value
                    .present()
                    .single()
            after.value.value to after.producer shouldBe (2.0 to EngineId("engine-c"))
            after.since shouldBe before.since
        }
    }

    test("OBSERVE-16 one value that changes sends that value and not the others of the list") {
        val sessions = testScope.sessions()
        val players = List(3) { sessions.player() }
        val writer = VigorWriter(*players.map { it.protagonist to 1.0 }.toTypedArray())
        val producer = Vigors(sessions, "engine-a", writer)
        val reader = sessions.reader("engine-b")
        players.forEach { sessions.joined(producer.engine.engine, it) }
        reader.observation.watch(LiveQuery<Vigor>(VigorShape().declaration)).use { watch ->
            sessions.passes()
            producer.beats.beat()
            sessions.passes()
            watch.state.value
                .present()
                .size shouldBe 3
            val bucket = (sessions.messaging().buckets.open(ObservationsBucket.name(sessions.realm)) as KeyValueOpen.Opened).bucket
            val written = sessions.store.record(bucket, "mirror.>")
            sessions.store.settle()
            val before = written.seen.size

            writer.levels[players.first().protagonist] = 9.0
            producer.beats.beat()
            sessions.passes()

            watch.state.value
                .present()
                .map { it.value.value }
                .sorted() shouldBe listOf(1.0, 1.0, 9.0)
            written.seen.size - before shouldBe 1
            written.stop()
        }
    }

    test("OBSERVE-17 a value an engine works out without any writer has a producer, on that engine and for the others") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val since =
            sessions.store
                .clock()
                .instant()
                .minusSeconds(90)
        val open = LiveQuery<Vigor>(VigorShape().declaration)
        val bound = open.copy(bound = mapOf("protagonist" to session.protagonist))
        val reader = sessions.reader("engine-b")
        val elsewhere = listOf(open, bound).map { reader.observation.watch(it) }
        val one = reader.observation.watch(vigorKey(session.protagonist))
        sessions.passes()
        (elsewhere + one).forEach { it.state.value shouldBe Observation.Unavailable(Observation.Reason.NO_PRODUCER) }

        val parts = listOf(ComputedVigor(4.0, since), VigorShape())
        val producer = DeliveryEngine.start(sessions, "engine-a", parts = parts, hears = emptySet(), codec = vigorCodec)
        val here = listOf(open, bound).map { producer.observation.watch(it) }
        sessions.passes()
        (here + elsewhere).forEach { it.state.value.present() shouldBe emptyList() }

        sessions.joined(producer.engine, session)
        sessions.passes()

        val expected = Mirrored(Vigor(session.protagonist, 4.0), EngineId("engine-a"), since)
        (here + elsewhere).forEach { it.state.value.present() shouldBe listOf(expected) }
        one.state.value.present() shouldBe expected
        (here + elsewhere + one).forEach { it.close() }
    }

    test("OBSERVE-18 a want whose keys are not the ones its type declares never reaches a producer") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val standing = ComputedStanding()
        val parts = listOf(standing, StandingShape())
        val producer = DeliveryEngine.start(sessions, "engine-a", parts = parts, hears = emptySet(), codec = vigorCodec)
        val reader = sessions.reader("engine-b")
        sessions.joined(producer.engine, session)
        val player = session.protagonist
        val place = ResourceIdentity<Entry>(ResourceId("square"))
        val one =
            mapOf(
                "missing" to listOf("protagonist" to player),
                "extra" to listOf("protagonist" to player, "place" to place, "other" to player),
                "duplicate" to listOf("protagonist" to player, "protagonist" to player, "place" to place),
                "wrong type" to listOf("protagonist" to player, "place" to player),
            )
        val every =
            mapOf(
                "extra bound" to listOf("place" to place, "other" to player),
                "duplicate bound" to listOf("place" to place, "place" to place),
                "wrong type bound" to listOf("place" to player),
            )
        val valid = listOf("place" to place, "protagonist" to player)
        sessions.want(reader.engine, "replaced", Watched.ValueWrapper(wantedStanding(valid)))
        sessions.passes()
        standing.asked.toSet() shouldBe setOf(standingKey(player, place))
        standing.asked.clear()

        one.forEach { (name, keys) ->
            sessions.want(
                reader.engine,
                name.filter(Char::isLetter),
                Watched.ValueWrapper(wantedStanding(keys)),
            )
        }
        every.forEach { (name, keys) ->
            sessions.want(reader.engine, name.filter(Char::isLetter), Watched.ValuesWrapper(wantedStanding(keys)))
        }
        sessions.want(reader.engine, "replaced", Watched.ValueWrapper(wantedStanding(one.getValue("missing"))))
        sessions.passes()
        standing.asked shouldBe emptyList()
        sessions.mirrorsBy(producer) shouldBe 0

        sessions.want(reader.engine, "valid", Watched.ValueWrapper(wantedStanding(valid)))
        sessions.passes()
        standing.asked.toSet() shouldBe setOf(standingKey(player, place))
        sessions.mirrorsBy(producer) shouldBe 1
    }

    test("OBSERVE-19 an engine can be observed without pretending it holds a player session") {
        val sessions = testScope.sessions()
        val notices = plainSource(Announced::class)
        val producer = DeliveryEngine.start(sessions, "engine-a", parts = listOf(notices, shared(Announced::class)), hears = emptySet())
        val reader = DeliveryEngine.start(sessions, "engine-b", hears = emptySet())
        val subject = Engine(producer.engine.id)
        reader.observation.watchElsewhere(Announced::class, subject).use { watch ->
            sessions.passes()
            watch.state.value shouldBe Observation.Present(Unit)
            val heard = mutableListOf<Observed<Announced>>()
            sessions.store.scope.launch(start = CoroutineStart.UNDISPATCHED) { watch.occurrences.collect { heard += it } }
            notices.fire(Announced(subject, "ready"))
            sessions.passes()
            heard.map { it.event.message } shouldBe listOf("ready")
        }
    }

    test("OBSERVE-20 an old list row cannot restore a player after their session ended") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val producer = Vigors(sessions, "engine-a", VigorWriter(session.protagonist to 1.0))
        val reader = sessions.reader("engine-b")
        val run = producer.engine.engine
        sessions.joined(run, session)
        val query = LiveQuery<Vigor>(VigorShape().declaration)
        reader.observation.watch(query).use { watch ->
            sessions.passes()
            producer.beats.beat()
            sessions.passes()
            val old =
                watch.state.value
                    .present()
                    .single()
            val claims = run.keeper.claims.mapValues { it.value.id }
            run.online.quit(session)
            sessions.passes()
            watch.state.value.present() shouldBe emptyList()

            sessions.forge(DeliveryEngine.serviceOf(run.id.value), run, old.value, claims, Wanted.Every(query))
            sessions.passes()

            watch.state.value.present() shouldBe emptyList()
        }
    }

    test("OBSERVE-26 an event watch tells a player nobody holds from a server without a source") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val server = DeliveryEngine.start(sessions, "engine-a", hears = emptySet())
        val reader = sessions.reader("engine-b")
        reader.observation.watchElsewhere(Said::class, session.protagonist).use { watch ->
            sessions.passes()
            watch.state.value shouldBe Observation.Unavailable(Observation.Reason.NOT_HELD)

            sessions.joined(server.engine, session)
            sessions.passes()
            watch.state.value shouldBe Observation.Unavailable(Observation.Reason.NO_PRODUCER)
        }
    }

    test("OBSERVE-21 a subject alone cannot open a source that needs a subscription") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val chat = TestSource(Said::class, String::class)
        val producer = DeliveryEngine.start(sessions, "engine-a", parts = listOf(chat, shared(Said::class)), hears = emptySet())
        val reader = sessions.reader("engine-b")
        sessions.joined(producer.engine, session)
        reader.observation.watchElsewhere(Said::class, session.protagonist).use { watch ->
            sessions.passes()
            watch.state.value shouldBe Observation.Unavailable(Observation.Reason.NO_PRODUCER)
            chat.open shouldBe false
        }
    }

    test("OBSERVE-22 remote demand uses the global key of a source that observes once for all players") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val chat = plainSource(Said::class)
        val global =
            object : Source<Said, Unit> by chat {
                override fun subjects(
                    subscription: Unit,
                    held: Set<Identity>,
                    shape: EventShape<Said>?,
                ): Set<Identity?> = setOf(null)
            }
        val producer = DeliveryEngine.start(sessions, "engine-a", parts = listOf(global, shared(Said::class)), hears = emptySet())
        val reader = sessions.reader("engine-b")
        sessions.joined(producer.engine, session)
        reader.observation.watchElsewhere(Said::class, session.protagonist).use { watch ->
            sessions.passes()
            watch.state.value shouldBe Observation.Present(Unit)
            chat.keys shouldBe setOf(EventKey(null, Unit))
        }
    }

    test("OBSERVE-23 a released topic is forgotten and a new follow of the same key survives a delayed close") {
        val follow = RowFollow(ObservationCodec(vigorCodec), "here") { true }
        val wanted = Wanted.One(vigorKey(testScope.sessions().player().protagonist))
        val filter = RowKey.mirrorsOf("topic")
        val topics = mapOf("topic" to wanted)
        follow.name(topics)
        follow.apply(LeaseChange.Opened(filter))
        follow.name(emptyMap())
        follow.name(topics)
        (follow.apply(LeaseChange.Closed(filter)) != null) shouldBe true
        follow.apply(LeaseChange.Opened(filter))
        (follow.apply(LeaseChange.Caught(filter)) != null) shouldBe true
        follow.name(emptyMap())
        (follow.apply(LeaseChange.Closed(filter)) != null) shouldBe true
        follow.apply(LeaseChange.Closed(filter)) shouldBe null
    }

    test("OBSERVE-24 a current holder cannot answer a bound watch with another player's value") {
        val sessions = testScope.sessions()
        val target = sessions.player()
        val other = sessions.player()
        val producer = Vigors(sessions, "engine-a", VigorWriter(target.protagonist to 1.0))
        val reader = sessions.reader("engine-b")
        val run = producer.engine.engine
        sessions.joined(run, target)
        sessions.joined(run, other)
        val key = vigorKey(target.protagonist)
        val query = LiveQuery<Vigor>(key.declaration, key.identities)
        val one = reader.observation.watch(key)
        val bound = reader.observation.watch(query)
        sessions.passes()
        producer.beats.beat()
        sessions.passes()
        val service = DeliveryEngine.serviceOf(run.id.value)
        val claims = run.keeper.claims.mapValues { it.value.id }
        val wrong = Vigor(other.protagonist, 99.0)
        sessions.forge(service, run, wrong, claims.filterKeys { it == other }, Wanted.Every(query))
        sessions.forge(service, run, wrong, claims.filterKeys { it == target }, Wanted.One(key))
        sessions.passes()

        val single = (one.state.value as? Observation.Present)?.value?.value
        val listed =
            bound.state.value
                .present()
                .map { it.value }
        listOf(single == wrong, wrong in listed) shouldBe listOf(false, false)
        listed shouldBe listOf(Vigor(target.protagonist, 1.0))
        one.close()
        bound.close()
    }

    test("OBSERVE-10 each engine shows how far every other one is with the publication") {
        val sessions = testScope.sessions()
        val first = sessions.reader("engine-a")
        val second = sessions.reader("engine-b")
        first.content.value = ContentReport.ActiveWrapper(PublicationId(value = "publication-7"))
        second.content.value = ContentReport.FailedWrapper("A page is missing")
        sessions.passes()

        val expected =
            mapOf(
                EngineId("engine-a") to ContentReport.ActiveWrapper(PublicationId(value = "publication-7")),
                EngineId("engine-b") to ContentReport.FailedWrapper("A page is missing"),
            )
        first.observation.engines.value shouldBe expected
        second.observation.engines.value shouldBe expected
        val buckets = sessions.messaging().buckets
        publicationReports(buckets, sessions.realm, DeliveryEngine.serviceOf("engine-a")) shouldBe
            listOf(ContentReport.ActiveWrapper(PublicationId(value = "publication-7")))
        publicationReports(buckets, sessions.realm, "service-of-nobody") shouldBe emptyList()
    }
}

/** Longer than two players' sessions must be apart to tell which is older. */
private val OLDER = SessionHarness.DEMAND_GRACE

/** Long enough to ask again after a lost reply. */
private val LOST_REPLY = SessionHarness.DEMAND_GRACE * 5

private suspend fun TestScope.sessions(): SessionHarness = SessionHarness(KeyValueStore.Memory(this)).apply { createBucket() }

/** Lets every row reach every engine and ended demand close. */
private suspend fun SessionHarness.passes() = store.advance(SessionHarness.DEMAND_GRACE * 2)

/** An engine that only observes. */
private suspend fun SessionHarness.reader(id: String) =
    DeliveryEngine.start(this, id, parts = listOf(VigorShape(), shared(Said::class)), hears = emptySet(), codec = vigorCodec)

private fun <V> Observation<V>.present(): V = (this as Observation.Present).value

/** Sends [request] as [service], which is who the broker says calls. */
private suspend fun SessionHarness.observe(
    service: String,
    request: ObserveOccurrencesRequest,
): ObserveOccurrencesResponse {
    val scope = RealmServiceRouteScope(SessionHarness.ORGANIZATION, realm, service)
    val caller = messaging(DeliveryEngine.inboxOf(service)).communicator
    val result = caller.request(scope.engineObserve("engine-b"), EngineObserveAddress(scope, "engine-b"), request)
    return (result as CommunicationResult.Success).value
}

private fun wantedStanding(keys: List<Pair<String, Identity>>): WatchedValue =
    WatchedValue(
        declaration = StandingShape().declaration,
        keys = keys.map { (role, identity) -> WatchedKey(role = role, identity = vigorCodec.encode(identity)) },
    )

/** Writes that [engine] wants [watched], as its own service, in the row called [name]. */
private suspend fun SessionHarness.want(
    engine: HarnessEngine,
    name: String,
    watched: Watched,
) {
    val now = store.clock().instant()
    val row = ObservationRow.InterestWrapper(InterestRow(watched = watched, watches = emptyList()))
    val key = RowKey(RowKind.INTEREST, name, RowKey.NONE, DeliveryEngine.serviceOf(engine.id.value), tokenOf(engine.activation)).text
    val value = RowLeaseCodec.encode(LeaseEntry(LeaseState.Held(engine.id, now, engine.activation, name), RowBody(row)))
    putRow(key, value)
}

private suspend fun SessionHarness.putRow(
    key: String,
    value: ByteArray,
) {
    val bucket = (messaging().buckets.open(ObservationsBucket.name(realm)) as KeyValueOpen.Opened).bucket
    val ttl = DeliveryEngine.OBSERVATION.rows.ttl
    val written =
        when (val before = bucket.get(key)) {
            is KeyValueRead.Found -> bucket.update(key, value, ttl, before.entry.revision)
            else -> bucket.create(key, value, ttl)
        }
    check(written is KeyValueWrite.Written) { "$written" }
}

/** How many answers [producer] gives now. */
private suspend fun SessionHarness.mirrorsBy(producer: DeliveryEngine): Int {
    val bucket = (messaging().buckets.open(ObservationsBucket.name(realm)) as KeyValueOpen.Opened).bucket
    val service = DeliveryEngine.serviceOf(producer.engine.id.value)
    val rows = store.record(bucket, RowKey(RowKind.MIRROR, "*", "*", service, "*").text)
    store.settle()
    rows.stop()
    return rows.seen
        .filterIsInstance<Seen.Put>()
        .count { RowLeaseCodec.decode(it.value.toByteArray())?.state is LeaseState.Held }
}

/** Writes that [value] holds on [engine] as [service], which the broker lets it do under its own key only. */
private suspend fun SessionHarness.forge(
    service: String,
    engine: HarnessEngine,
    value: Vigor,
    claims: Map<Session, String>,
    wanted: Wanted = Wanted.One(vigorKey(value.protagonist)),
) {
    val codec = ObservationCodec(vigorCodec)
    val topic = codec.topic(checkNotNull(codec.watched(wanted)))
    val now = store.clock().instant()
    val item = if (wanted is Wanted.Every) codec.item(vigorKey(value.protagonist)) else RowKey.NONE
    val row = codec.mirror(OwnAnswer(claims, now, Told.Present(value, now)))
    putRow(
        RowKey(RowKind.MIRROR, topic, item, service, tokenOf(engine.activation)).text,
        RowLeaseCodec.encode(LeaseEntry(LeaseState.Held(engine.id, now, engine.activation, "forged"), RowBody(row))),
    )
}

/** An engine with a producer of vigor that nobody on it reads. */
private class Vigors private constructor(
    val engine: DeliveryEngine,
    val beats: Beats,
) {
    companion object {
        suspend operator fun invoke(
            sessions: SessionHarness,
            id: String,
            writer: VigorWriter,
            codec: StoredCodec = vigorCodec,
        ): Vigors {
            val beats = Beats()
            val parts = listOf(beats, writer, VigorShape())
            return Vigors(DeliveryEngine.start(sessions, id, parts = parts, hears = emptySet(), codec = codec), beats)
        }
    }
}

/** A player on engine-a, which has the source of what they say, and engine-b, which only observes. */
private class Talking private constructor(
    val source: DeliveryEngine,
    val reader: DeliveryEngine,
    val chat: TestSource<Said, Unit>,
    val session: Session,
) {
    val player: Protagonist = session.protagonist

    companion object {
        suspend operator fun invoke(
            sessions: SessionHarness,
            lost: Int = 0,
        ): Talking {
            val chat = plainSource(Said::class)
            val source =
                DeliveryEngine.start(
                    sessions,
                    "engine-a",
                    parts = listOf(chat, shared(Said::class)),
                    hears = emptySet(),
                    codec = vigorCodec,
                ) { LostReply(it, lost = lost) }
            val reader = sessions.reader("engine-b")
            val session = sessions.player()
            sessions.joined(source.engine, session)
            sessions.joined(reader.engine, Session(session.protagonist, SessionId("panel")))
            sessions.passes()
            return Talking(source, reader, chat, session)
        }
    }
}
