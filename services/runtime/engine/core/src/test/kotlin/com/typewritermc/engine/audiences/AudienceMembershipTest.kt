package com.typewritermc.engine.audiences

import com.typewritermc.engine.events.protagonistOutput
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.live.Beats
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.live.VigorWriter
import com.typewritermc.engine.live.vigorFormulas
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.TestClock
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.instant
import com.typewritermc.engine.values.testing.link
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.formula.ContentReferences
import com.typewritermc.formula.Formula
import com.typewritermc.formula.FormulaReference
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.Var
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.evidence.EvidenceLane
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.evidence.InspectionAccess
import com.typewritermc.evidence.InspectionAnswer
import com.typewritermc.evidence.InspectionRequest
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.live.LiveAnswer
import com.typewritermc.stored.Added
import com.typewritermc.stored.Because
import com.typewritermc.stored.Removed
import com.typewritermc.types.Ref
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.ints.shouldBeLessThanOrEqual
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlin.time.Duration.Companion.seconds

/** Audience membership follows live values, and its triggers tell a real change from tracking. */
val AudienceMembershipTest by testSuite {
    val alex = protagonist("alex")
    val steps = arrayOf(stepEntry("entered"), stepEntry("left"))

    /** One beat at [vigor], with the ticks a started step needs. */
    suspend fun EventHarness.beatAt(
        beats: Beats,
        writer: VigorWriter,
        vigor: Double,
    ) {
        writer.levels[alex] = vigor
        beats.beat()
        repeat(3) { tick() }
    }

    test("crossing a threshold enters and leaves once, and quitting or inspecting does neither") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        val reached = StepsReached()
        EventHarness(*audienceParts(beats, writer, reached)).use { events ->
            events.publish(
                FormulaPublication(
                    audience("wounded", "vigor < 15", "reaction"),
                    reaction(fireOnJoin = false),
                    *steps,
                ).content(vigorFormulas),
            )
            events.beatAt(beats, writer, 20.0)
            reached.names shouldBe emptyList()

            events.beatAt(beats, writer, 9.0)
            events.beatAt(beats, writer, 8.0)
            reached.names shouldContainExactly listOf("entered")

            val inspecting = events.observe(LiveValue(InAudienceKey(alex, ResourceIdentity(ResourceId("wounded")))))
            events.beatAt(beats, writer, 7.0)
            inspecting.close()
            events.afterGrace()
            events.beatAt(beats, writer, 6.0)
            reached.names shouldContainExactly listOf("entered")

            events.leave(alex)
            repeat(3) { events.tick() }
            events.join(alex)
            repeat(3) { events.tick() }
            reached.names shouldContainExactly listOf("entered")

            events.beatAt(beats, writer, 20.0)
            reached.names shouldContainExactly listOf("entered", "left")
        }
    }

    test("entering and leaving are recorded as such, with the audience, and begin what follows") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        val everybody =
            object : InspectionAccess {
                override suspend fun permits(request: InspectionRequest) = true
            }
        EventHarness(*audienceParts(beats, writer, StepsReached()), everybody, workers = 1).use { events ->
            events.publish(
                FormulaPublication(
                    audience("wounded", "vigor < 15", "reaction"),
                    reaction(fireOnJoin = false),
                    *steps,
                ).content(vigorFormulas),
            )
            events.beatAt(beats, writer, 20.0)
            val viewer = Session(Protagonist(PrincipalId(PrincipalId.USER, "inspector")), SessionId("tab"))

            suspend fun records() =
                events.evidence
                    .read(viewer, EvidenceLane.Player(alex))
                    .shouldBeInstanceOf<InspectionAnswer.Page>()
                    .page.records
            records()
            events.beatAt(beats, writer, 9.0)
            events.beatAt(beats, writer, 20.0)

            val moves = records().filter { it.declaration == InAudienceLiveShape().declaration }
            moves.map { it.event to it.entry }.distinct() shouldContainExactly
                listOf(Added::class, Removed::class).map { it.java.name to ResourceId("reaction") }
            records().filter { it.step == EvidenceStep.Started && it.root != null }.map { it.entry to it.root?.event } shouldContainExactly
                listOf(ResourceId("entered") to Added::class.java.name, ResourceId("left") to Removed::class.java.name)
        }
    }

    test("a criterion that reads the clock lets in and out as its times come") {
        val clock = TestClock()
        val opening = clock.evaluationTime() + 2.seconds
        val reached = StepsReached()
        EventHarness(*audienceParts(Beats(), VigorWriter(alex to 20.0), reached), clock = clock).use { events ->
            events.publish(
                FormulaPublication(
                    definition("opening", instant, Var.Value(opening)),
                    definition("closing", instant, Var.Value(opening + 2.seconds)),
                    audience("evening", "now >= opening && now < closing", "reaction", names = arrayOf("opening", "closing")),
                    reaction(fireOnJoin = false),
                    *steps,
                ).content(vigorFormulas),
            )

            suspend fun afterTwoSeconds() {
                clock += 2.seconds
                events.second()
                repeat(3) { events.tick() }
            }
            repeat(3) { events.tick() }
            reached.names shouldBe emptyList()

            afterTwoSeconds()
            reached.names shouldContainExactly listOf("entered")

            afterTwoSeconds()
            reached.names shouldContainExactly listOf("entered", "left")
        }
    }

    test("a link of an audience whose condition is not met does not start its entry") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        val reached = StepsReached()
        EventHarness(*audienceParts(beats, writer, reached)).use { events ->
            val source = "vigor(protagonist = protagonist) < 5"
            val given = TextSpan(20, 31)
            val theirs = FormulaReference(given, Ref<ContentReferences.Source, Resource>(ResourceId("reaction")), protagonistOutput.name)
            val badly = link("entered", Var.Computed(Formula(source, listOf(theirs))))
            val reaction = reaction(fireOnJoin = false).run { copy(value = (value as TriggerAudienceEntry).copy(onEnter = listOf(badly))) }
            events.publish(FormulaPublication(audience("wounded", "vigor < 15", "reaction"), reaction, *steps).content(vigorFormulas))

            for (vigor in listOf(20.0, 9.0, 20.0, 4.0)) events.beatAt(beats, writer, vigor)

            reached.names shouldContainExactly listOf("left", "entered")
        }
    }

    test("joining an audience enters it when the entry fires on join") {
        val beats = Beats()
        val writer = VigorWriter(alex to 9.0)
        val reached = StepsReached()
        EventHarness(*audienceParts(beats, writer, reached)).use { events ->
            events.publish(
                FormulaPublication(
                    audience("wounded", "vigor < 15", "reaction"),
                    reaction(fireOnJoin = true),
                    *steps,
                ).content(vigorFormulas),
            )
            repeat(3) { events.tick() }

            reached.names shouldContainExactly listOf("entered")
        }
    }

    test("a nested audience needs its parent too, and leaves with it") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        val reached = StepsReached()
        EventHarness(*audienceParts(beats, writer, reached)).use { events ->
            events.publish(
                FormulaPublication(
                    audience("wounded", "vigor < 15", "alive"),
                    audience("alive", "vigor > 5", "reaction"),
                    reaction(fireOnJoin = false),
                    *steps,
                ).content(vigorFormulas),
            )
            events.beatAt(beats, writer, 20.0)
            events.beatAt(beats, writer, 9.0)
            reached.names shouldContainExactly listOf("entered")

            events.beatAt(beats, writer, 20.0)
            reached.names shouldContainExactly listOf("entered", "left")
        }
    }

    test("a value that is gone holds nobody, unless the formula says what then") {
        val beats = Beats()
        val writer = VigorWriter(alex to 9.0)
        val reached = StepsReached()
        EventHarness(*audienceParts(beats, writer, reached)).use { events ->
            events.publish(
                FormulaPublication(
                    audience("strict", "vigor < 15"),
                    audience("lenient", "(vigor.orNull ?: 0.0) < 15"),
                ).content(vigorFormulas),
            )

            fun inside(id: String) = events.observe(LiveValue(InAudienceKey(alex, ResourceIdentity(ResourceId(id)))))
            inside("strict")
            inside("lenient")
            events.tick()
            writer.levels -= alex
            beats.beat()
            events.tick()

            fun answer(id: String) = events.read(LiveValue(InAudienceKey(alex, ResourceIdentity(ResourceId(id)))))
            answer("strict") shouldBe
                LiveAnswer.Absent(Because.Value)
            answer("lenient") shouldBe
                LiveAnswer.Present(InAudience(alex, ResourceIdentity(ResourceId("lenient"))))
        }
    }

    test("a criterion that reads a value still loading has no answer, also inside a predicate") {
        val beats = Beats()
        val writer = VigorWriter(alex to 9.0)
        val reached = StepsReached()
        EventHarness(*audienceParts(beats, writer, reached)).use { events ->
            events.publish(FormulaPublication(audience("wounded", "[1].any { vigor < 15 }")).content(vigorFormulas))
            val wounded = LiveValue(InAudienceKey(alex, ResourceIdentity(ResourceId("wounded"))))
            events.observe(wounded)

            shouldThrow<NotLoaded> { events.read(wounded) }
            events.tick()
            events.read(wounded) shouldBe LiveAnswer.Present(InAudience(alex, ResourceIdentity(ResourceId("wounded"))))
        }
    }

    test("a slow criterion holds up no tick, and what came in meanwhile is evaluated once") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        val reached = StepsReached()
        val gate = Gate()
        EventHarness(*audienceParts(beats, writer, reached)).use { events ->
            events.publish(
                FormulaPublication(audience("wounded", "vigor < 15", "reaction"), reaction(fireOnJoin = false), *steps)
                    .content(vigorFormulas(gate::pass)),
            )
            events.beatAt(beats, writer, 20.0)

            gate.hold()
            for (vigor in listOf(9.0, 25.0, 8.0)) {
                writer.levels[alex] = vigor
                beats.beat()
                events.tickEndsSoon()
                gate.reached()
            }
            val whileHeld = gate.passes
            gate.release()
            events.settled()
            repeat(3) { events.tick() }

            reached.names shouldContainExactly listOf("entered")
            (gate.passes - whileHeld) shouldBeLessThanOrEqual 2
        }
    }

    test("a protagonist who left while a slow criterion was working enters nothing") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        val reached = StepsReached()
        val gate = Gate()
        EventHarness(*audienceParts(beats, writer, reached)).use { events ->
            events.publish(
                FormulaPublication(audience("wounded", "vigor < 15", "reaction"), reaction(fireOnJoin = false), *steps)
                    .content(vigorFormulas(gate::pass)),
            )
            events.beatAt(beats, writer, 20.0)

            gate.hold()
            writer.levels[alex] = 9.0
            beats.beat()
            events.tickEndsSoon()
            gate.reached()
            soon { events.leave(alex) }
            gate.release()
            events.settled()
            repeat(3) { events.tick() }

            reached.names shouldBe emptyList()
        }
    }

    test("a publication while a slow criterion is working decides with its own criterion") {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0)
        val reached = StepsReached()
        val gate = Gate()
        EventHarness(*audienceParts(beats, writer, reached)).use { events ->
            fun content(criterion: String) =
                FormulaPublication(audience("wounded", criterion, "reaction"), reaction(fireOnJoin = false), *steps)
                    .content(vigorFormulas(gate::pass))
            events.publish(content("vigor < 15"))
            events.beatAt(beats, writer, 20.0)

            gate.hold()
            writer.levels[alex] = 9.0
            beats.beat()
            events.tickEndsSoon()
            gate.reached()
            soon { events.publish(content("vigor < 5")) }
            gate.release()
            events.settled()
            repeat(3) { events.tick() }

            reached.names shouldBe emptyList()
        }
    }
}
