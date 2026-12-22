package com.typewritermc.engine.audiences

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.live.Beats
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.live.VigorShape
import com.typewritermc.engine.live.VigorWriter
import com.typewritermc.engine.live.vigorFormulas
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.EnginePart
import com.typewritermc.formula.Var
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.AddedEventShape
import com.typewritermc.stored.RemovedEventShape
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe

private fun audience(
    id: String,
    criterion: String,
    vararg children: String,
): PublishedResource =
    PublishedResource(
        id,
        FormulaAudienceEntryDefinition.id.use(),
        FormulaAudienceEntry(
            page = Ref(ResourceId("manifest")),
            name = id,
            placement = GraphPlacement(),
            children = children.mapTo(linkedSetOf()) { Ref(ResourceId(it)) },
            criterion = Var.Computed(formula(criterion)),
        ),
    )

private fun reaction(fireOnJoin: Boolean): PublishedResource =
    PublishedResource(
        "reaction",
        TriggerAudienceEntryDefinition.id.use(),
        TriggerAudienceEntry(
            page = Ref(ResourceId("manifest")),
            name = "reaction",
            placement = GraphPlacement(),
            onEnter = setOf(Ref(ResourceId("entered"))),
            onExit = setOf(Ref(ResourceId("left"))),
            fireOnJoin = fireOnJoin,
        ),
    )

/** Audience membership follows live values, and its triggers tell a real change from tracking. */
val AudienceMembershipTest by testSuite {
    val alex = protagonist("alex")
    val steps = arrayOf(saidEntry("entered", Var.Value(false)), saidEntry("left", Var.Value(false)))

    fun parts(
        beats: Beats,
        writer: VigorWriter,
        reached: StepsReached,
    ): Array<EnginePart> =
        arrayOf(
            beats,
            writer,
            VigorShape(),
            InAudienceLiveShape(),
            AudienceMembership(),
            AddedInAudience_enterHandler(),
            RemovedInAudience_leaveHandler(),
            AddedEventShape(),
            RemovedEventShape(),
            reached.handler,
        )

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
        EventHarness(*parts(beats, writer, reached)).use { events ->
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

    test("joining an audience enters it when the entry fires on join") {
        val beats = Beats()
        val writer = VigorWriter(alex to 9.0)
        val reached = StepsReached()
        EventHarness(*parts(beats, writer, reached)).use { events ->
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
        EventHarness(*parts(beats, writer, reached)).use { events ->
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
        EventHarness(*parts(beats, writer, reached)).use { events ->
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
                com.typewritermc.live.LiveAnswer
                    .Absent(com.typewritermc.stored.Because.Value)
            answer("lenient") shouldBe
                com.typewritermc.live.LiveAnswer
                    .Present(InAudience(alex, ResourceIdentity(ResourceId("lenient"))))
        }
    }
}
