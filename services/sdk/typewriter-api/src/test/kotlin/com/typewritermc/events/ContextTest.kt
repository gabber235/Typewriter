package com.typewritermc.events

import com.typewritermc.elements.Entry
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import kotlin.reflect.typeOf

/** What a chain carries, and what stays with the one step it is for. */
val ContextTest by testSuite {
    val amount = Output<Int>("amount", typeOf<Int>())
    val reason = Output<String>("reason", typeOf<String>())

    fun entry(
        id: String,
        vararg instance: String,
    ) = ResourceIdentity<Entry>(ResourceId(id), InstancePath(instance.toList()))

    val toll = entry("toll")
    val reward = entry("reward")

    test("two producers of the same output each keep their own value") {
        val context = Context.EMPTY.producing(toll, listOf(amount.of(5))).producing(reward, listOf(amount.of(50)))

        context.output(toll, amount) shouldBe 5
        context.output(reward, amount) shouldBe 50
    }

    test("two instances of one resource are two producers") {
        val hilltop = entry("toll", "hilltop")
        val riverside = entry("toll", "riverside")
        val context = Context.EMPTY.producing(hilltop, listOf(amount.of(5))).producing(riverside, listOf(amount.of(9)))

        context.output(hilltop, amount) shouldBe 5
        context.output(riverside, amount) shouldBe 9
        context.output(toll, amount) shouldBe null
    }

    test("a second visit replaces all the entry produced before, also what its new branch does not give") {
        val first = Context.EMPTY.producing(reward, listOf(amount.of(50))).producing(toll, listOf(amount.of(5), reason.of("paid")))
        val second = first.producing(toll, listOf(amount.of(7)))

        second.output(toll, amount) shouldBe 7
        second.output(toll, reason) shouldBe null
        second.output(reward, amount) shouldBe 50
        second.producing(toll, emptyList()) shouldBe Context.EMPTY.producing(reward, listOf(amount.of(50)))
    }

    test("what one branch produces does not reach the branch beside it") {
        val shared = Context.EMPTY.producing(toll, listOf(amount.of(5)))
        val left = shared.producing(reward, listOf(amount.of(50)))
        val right = shared.producing(toll, listOf(amount.of(6)))

        shared.output(toll, amount) shouldBe 5
        left.output(toll, amount) shouldBe 5
        right.output(reward, amount) shouldBe null
    }

    test("an output is only found as the type it was declared with, and one entry gives a name once") {
        val context = Context.EMPTY.producing(toll, listOf(amount.of(5)))

        context.output(toll, Output<String>("amount", typeOf<String>())) shouldBe null
        shouldThrow<IllegalArgumentException> { context.producing(toll, listOf(amount.of(5), amount.of(6))) }
    }

    test("inputs of one type are told apart by name and stay with their step, while the chain's own records go on") {
        val step =
            Context.EMPTY
                .with("the event")
                .producing(toll, listOf(amount.of(5)))
                .withInput("previous", 1)
                .withInput("value", 2)
                .withInput("nothing", null)

        step.inputs shouldBe mapOf("previous" to 1, "value" to 2, "nothing" to null)

        val next = step.forNextStep()
        next.inputs shouldBe emptyMap()
        next.get(String::class) shouldBe "the event"
        next.output(toll, amount) shouldBe 5
    }

    test("contexts differ when an entry produced something else, so their starts do not merge") {
        Context.EMPTY.producing(toll, listOf(amount.of(5))) shouldBe Context.EMPTY.producing(toll, listOf(amount.of(5)))
        Context.EMPTY.producing(toll, listOf(amount.of(5))) shouldNotBe Context.EMPTY.producing(toll, listOf(amount.of(6)))
        Context.EMPTY.producing(toll, listOf(amount.of(5))) shouldNotBe Context.EMPTY.producing(reward, listOf(amount.of(5)))
    }
}
