package com.typewritermc.engine.delivery

import com.typewritermc.elements.Entry
import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.events.ChainSeed
import com.typewritermc.engine.events.EventOrigin
import com.typewritermc.engine.events.eventOutput
import com.typewritermc.engine.events.originOf
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.StepEntry
import com.typewritermc.engine.values.testing.inputId
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.Context
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe

/** A step of a chain is the same step on the engine it is sent to. */
val StepCodecTest by testSuite {
    val codec = StepCodec(DeliveryEngine.CODEC)
    val content =
        FormulaPublication(
            saidEntry("start", next = listOf("reward")),
            stepEntry("reward", inputs = mapOf("amount" to int)),
        ).content()
    val start = ResourceIdentity<Entry>(ResourceId("start"))
    val reward = ResourceIdentity<StepEntry>(ResourceId("reward"))
    val sam = protagonist("sam")
    val occurrence = OccurrenceId(OccurrenceSource.Service("engine-a"), "run", "7")
    val step = TriggeredEvent(reward, checkNotNull(content.entry(reward)).entry, sam)
    val brought =
        Context.EMPTY
            .with(ChainSeed("chain", "step"))
            .producing(start, listOf(eventOutput(Said::class).of(Said(protagonist("alex"), "hello"))))
            .arrivingAt(reward, mapOf(inputId(0) to 5))

    test("all the chain knows and what it draws its chances from arrive, while the server it came from stays unproven") {
        val arrived = checkNotNull(codec.decode(codec.encode(step, Arriving(brought, content)), occurrence, content))

        arrived.event shouldBe step
        arrived.brought.outputs shouldBe brought.outputs
        arrived.brought.filled shouldBe brought.filled
        arrived.brought.get(ChainSeed::class) shouldBe ChainSeed("chain", "step")
        arrived.brought.get(OccurrenceId::class) shouldBe occurrence
        arrived.brought.originOf(start) shouldBe EventOrigin(null)
    }

    test("an engine without the entry finds no step, before it reads anything the chain brings") {
        val sent = codec.encode(step, Arriving(brought, content))

        codec.decode(sent, occurrence, FormulaPublication(stepEntry("other")).content()) shouldBe null
    }

    test("a value its entry does not declare goes nowhere") {
        val undeclared = brought.producing(start, mapOf("surprise" to 3))

        shouldThrow<IllegalStateException> { codec.encode(step, Arriving(undeclared, content)) }
    }
}
