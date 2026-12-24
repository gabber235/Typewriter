package com.typewritermc.engine.audiences

import com.typewritermc.engine.events.ChangedWatchedBoolean_startHandler
import com.typewritermc.engine.events.WatchedBooleanLiveShape
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.live.Beats
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.live.VigorWriter
import com.typewritermc.engine.live.onceTrue
import com.typewritermc.engine.live.vigorFormulas
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.formula.Var
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.orNull
import com.typewritermc.stored.Because
import com.typewritermc.stored.ChangedEventShape
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.comparables.shouldBeGreaterThan
import io.kotest.matchers.shouldBe
import java.time.Instant

/** Who is in an audience, since when, and what a criterion and any other formula read of it. */
val AudienceMembersTest by testSuite {
    val alex = protagonist("alex")
    val blair = protagonist("blair")
    val casey = protagonist("casey")

    class Audiences : AutoCloseable {
        val beats = Beats()
        val writer = VigorWriter(alex to 20.0, blair to 20.0, casey to 20.0)
        val reached = StepsReached()
        private val followed = linkedSetOf<LiveValue<Members>>()
        val events =
            EventHarness(
                *audienceParts(beats, writer, reached),
                AudienceRosters(),
                MembersLiveShape(),
                WatchedBooleanLiveShape(),
                ChangedWatchedBoolean_startHandler(),
                ChangedEventShape(),
                held = emptySet(),
            )

        fun publish(vararg resources: PublishedResource) =
            events.publish(FormulaPublication(*resources, saidEntry("rest", Var.Value(false))).content(vigorFormulas))

        fun join(
            who: Protagonist,
            second: Long,
        ) = events.join(who, Instant.ofEpochSecond(second))

        /** Whoever follows an audience reads it again after each change, which is also what reaches what it newly needs. */
        suspend fun at(vararg vigor: Pair<Protagonist, Double>) {
            writer.levels += vigor
            repeat(3) {
                beats.beat()
                events.tick()
                followed.forEach { runCatching { events.read(it) } }
            }
        }

        fun follow(audience: String): AutoCloseable {
            val members = LiveValue(MembersKey(ResourceIdentity(ResourceId(audience))))
            val demand = events.observe(members)
            followed += members
            return AutoCloseable {
                followed -= members
                demand.close()
            }
        }

        fun members(audience: String): List<AudienceMember> =
            checkNotNull(events.read(LiveValue(MembersKey(ResourceIdentity(ResourceId(audience))))).orNull()).value

        fun inside(audience: String): List<Protagonist> = members(audience).map { it.protagonist }

        override fun close() = events.close()
    }

    test("a root considers everyone here by when they came, so a place that opens goes to the next") {
        Audiences().use { audiences ->
            audiences.publish(audience("first", "considered.sortedBy { it.since }.take(1).any { it.protagonist == protagonist }"))
            audiences.join(blair, second = 2)
            audiences.join(alex, second = 1)
            audiences.follow("first")
            audiences.at()
            audiences.inside("first") shouldContainExactly listOf(alex)

            audiences.events.leave(alex)
            audiences.at()
            audiences.inside("first") shouldContainExactly listOf(blair)

            audiences.join(alex, second = 3)
            audiences.at()
            audiences.inside("first") shouldContainExactly listOf(blair)
        }
    }

    test("a child considers who is in its parent, by when they entered that") {
        Audiences().use { audiences ->
            audiences.publish(
                audience("weak", "vigor < 10", "first"),
                audience("first", "considered.sortedBy { it.since }.take(1).any { it.protagonist == protagonist }"),
            )
            audiences.join(alex, second = 1)
            audiences.join(blair, second = 2)
            audiences.follow("first")
            audiences.at()
            audiences.inside("first").shouldBeEmpty()

            audiences.at(blair to 5.0)
            audiences.at(alex to 5.0)
            audiences.inside("first") shouldContainExactly listOf(blair)

            audiences.at(blair to 20.0)
            audiences.inside("first") shouldContainExactly listOf(alex)
        }
    }

    test("a member keeps when they entered while they stay, also when their audience is edited") {
        Audiences().use { audiences ->
            audiences.publish(audience("weak", "vigor < 10"))
            audiences.join(alex, second = 1)
            audiences.follow("weak")
            audiences.at(alex to 5.0)
            val entered = audiences.members("weak").single()
            entered.here shouldBe true

            audiences.at(alex to 4.0)
            audiences.publish(audience("weak", "vigor < 9"))
            audiences.join(blair, second = 2)
            audiences.at(alex to 3.0, blair to 3.0)

            audiences.inside("weak") shouldContainExactly listOf(alex, blair)
            audiences.members("weak").first() shouldBe entered
        }
    }

    // Nothing works the membership out in between, so leaving and coming back then is not known either.
    test("a member keeps when they entered while nothing reads their audience") {
        Audiences().use { audiences ->
            audiences.publish(audience("weak", "vigor < 10"))
            audiences.join(alex, second = 1)
            val reader = audiences.follow("weak")
            audiences.at(alex to 5.0)
            val entered = audiences.members("weak").single()

            reader.close()
            audiences.events.afterGrace()
            audiences.at(alex to 20.0)
            audiences.at(alex to 5.0)
            audiences.follow("weak")
            shouldThrow<NotLoaded> { audiences.members("weak") }
            audiences.at()

            audiences.members("weak") shouldContainExactly listOf(entered)
        }
    }

    // Rows: what ends the stay of alex.
    for ((ending, end) in mapOf<String, suspend Audiences.() -> Unit>(
        "leaving" to { at(alex to 20.0) },
        "a new session" to {
            events.leave(alex)
            join(alex, second = 1)
        },
        "taking the audience away" to {
            publish(audience("other", "vigor < 10"))
            at()
        },
    )) {
        test("$ending makes a member enter anew") {
            Audiences().use { audiences ->
                audiences.publish(audience("weak", "vigor < 10"))
                audiences.join(alex, second = 1)
                audiences.follow("weak")
                audiences.at(alex to 5.0)
                val entered = audiences.members("weak").single()

                audiences.end()
                audiences.publish(audience("weak", "vigor < 10"))
                audiences.at(alex to 5.0)

                audiences.members("weak").single().since shouldBeGreaterThan entered.since
            }
        }
    }

    test("someone who moved here keeps their place by when their session began elsewhere") {
        Audiences().use { audiences ->
            audiences.publish(audience("first", "considered.take(1).any { it.protagonist == protagonist }"))
            audiences.join(blair, second = 2)
            audiences.events.join(alex, connected = Instant.ofEpochSecond(3), began = Instant.ofEpochSecond(1))
            audiences.follow("first")
            audiences.at()

            audiences.inside("first") shouldContainExactly listOf(alex)
        }
    }

    test("players who came at the same time have one order") {
        Audiences().use { audiences ->
            audiences.publish(audience("all", "considered.size > 0"))
            listOf(casey, alex, blair).forEach { audiences.join(it, second = 1) }
            audiences.follow("all")
            audiences.at()

            audiences
                .members("all")
                .map { it.since }
                .zipWithNext()
                .all { (a, b) -> a <= b } shouldBe true
            audiences.events.read(Considered(ResourceIdentity(ResourceId("all")))).map { it.protagonist } shouldContainExactly
                listOf(alex, blair, casey)
        }
    }

    test("a panel user takes no place") {
        Audiences().use { audiences ->
            val panel = Protagonist(PrincipalId(PrincipalId.USER, "editor"))
            audiences.publish(audience("all", "considered.size < 3"))
            audiences.join(alex, second = 1)
            audiences.join(panel, second = 2)
            audiences.join(blair, second = 3)
            audiences.follow("all")
            audiences.at()

            audiences.inside("all") shouldContainExactlyInAnyOrder listOf(alex, blair)
        }
    }

    // Rows: what a formula outside the audience reads of it, and who it is true for once only alex is weak.
    for ((source, starts) in listOf(
        "inAudience(weak)" to listOf(alex),
        "weak.contains(protagonist)" to listOf(alex),
        "weak.members.any { it.protagonist == protagonist }" to listOf(alex),
        "weak.members.size == 1" to listOf(alex, blair),
    )) {
        test("any formula reads `$source` of an audience it names") {
            Audiences().use { audiences ->
                audiences.publish(audience("weak", "vigor < 10"), onceTrue("event", source, next = "rest", names = arrayOf("weak")))
                audiences.join(alex, second = 1)
                audiences.join(blair, second = 2)
                audiences.at()
                audiences.reached.runs.shouldBeEmpty()

                audiences.at(alex to 5.0)
                audiences.reached.runs.map { it.second } shouldContainExactlyInAnyOrder starts
            }
        }
    }

    test("an audience nobody published has no members to read") {
        Audiences().use { audiences ->
            audiences.publish(audience("weak", "vigor < 10"))
            audiences.join(alex, second = 1)
            audiences.at()

            (audiences.events.read(LiveValue(MembersKey(ResourceIdentity(ResourceId("rest"))))) is LiveAnswer.Absent) shouldBe true
        }
    }

    test("an audience that needs its own members holds nobody, and leaves the others alone") {
        Audiences().use { audiences ->
            audiences.publish(audience("loop", "loop.members.size < 5", names = arrayOf("loop")), audience("open", "vigor > 5"))
            audiences.join(alex, second = 1)
            audiences.follow("open")
            audiences.follow("loop")
            audiences.at()

            audiences.inside("open") shouldContainExactly listOf(alex)
            audiences.events.read(LiveValue(InAudienceKey(alex, ResourceIdentity(ResourceId("loop"))))) shouldBe
                LiveAnswer.Absent(Because.Value)
        }
    }
}
