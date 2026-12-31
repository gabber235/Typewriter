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
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.inputId
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.Context
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.evidence.ChainRoot
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.thingType
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.ResourceId
import com.typewritermc.types.integer
import com.typewritermc.types.toSkir
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.event.ChainValue
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.typed_value.PortableValue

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
            .with(ChainRoot(start.resource, "Said"))
            .producing(start, listOf(eventOutput(Said::class).of(Said(protagonist("alex"), "hello"))))
            .arrivingAt(reward, mapOf(inputId(0) to 5))

    test("all the chain knows and what it draws its chances from arrive, while the server it came from stays unproven") {
        val arrived = checkNotNull(codec.decode(codec.encode(step, Arriving(brought, content)), occurrence, content))

        arrived.event shouldBe step
        arrived.brought.outputs shouldBe brought.outputs
        arrived.brought.filled shouldBe brought.filled
        arrived.brought.get(ChainSeed::class) shouldBe ChainSeed("chain", "step")
        arrived.brought.get(ChainRoot::class) shouldBe ChainRoot(start.resource, "Said")
        arrived.brought.get(OccurrenceId::class) shouldBe occurrence
        arrived.brought.originOf(start) shouldBe EventOrigin(null)
    }

    test("an engine without the entry finds no step, before it reads anything the chain brings") {
        val sent = codec.encode(step, Arriving(brought, content))

        codec.decode(sent, occurrence, FormulaPublication(stepEntry("other")).content()) shouldBe null
    }

    test("what the changes of an entry keep arrives with the type those changes give it") {
        val keeping =
            FormulaPublication(
                stepEntry("start", next = listOf("reward"), changes = Var.Computed(formula("let found = [3, 5]"))),
                stepEntry("reward"),
            ).content()
        val context = Context.EMPTY.with(ChainSeed("chain", "step")).producing(start, mapOf("found" to listOf(3, 5)))

        val arrived = checkNotNull(codec.decode(codec.encode(step, Arriving(context, keeping)), occurrence, keeping))

        arrived.brought.outputs shouldBe context.outputs
    }

    test("what this publication no longer declares stays behind, since nothing in it can read that") {
        val gone = ResourceIdentity<Entry>(ResourceId("gone"))
        val earlier =
            brought
                .producing(gone, mapOf("amount" to 3))
                .arrivingAt(gone, mapOf(inputId(0) to 3))
                .producing(reward, mapOf("found" to 3))

        val arrived = checkNotNull(codec.decode(codec.encode(step, Arriving(earlier, content)), occurrence, content))

        arrived.brought.outputs.filterValues { it.isNotEmpty() } shouldBe brought.outputs
        arrived.brought.filled.filterValues { it.isNotEmpty() } shouldBe brought.filled
    }

    test("a value of a type that the server it arrives at does not have stays behind there, and the rest of the step arrives") {
        val sent = codec.encode(step, Arriving(brought, content))
        val gone = PortableValue(actualType = thingType(ResourceId("gone").toSkir()), payload = DataValue.integer(5L))
        val given = sent.outputs.map { of -> of.copy(values = of.values + ChainValue(name = "found", value = gone)) }

        val arrived = checkNotNull(codec.decode(sent.copy(outputs = given), occurrence, content))

        arrived.brought.outputs shouldBe brought.outputs
    }

    test("a value of a let stays behind when that let now gives another type") {
        val changed =
            FormulaPublication(
                stepEntry("start", next = listOf("reward"), changes = Var.Computed(formula("let found = \"five\""))),
                stepEntry("reward"),
            ).content()
        val context = Context.EMPTY.with(ChainSeed("chain", "step")).producing(start, mapOf("found" to 5))

        val arrived = checkNotNull(codec.decode(codec.encode(step, Arriving(context, changed)), occurrence, changed))

        arrived.brought.outputs[start].orEmpty() shouldBe emptyMap()
    }
}
