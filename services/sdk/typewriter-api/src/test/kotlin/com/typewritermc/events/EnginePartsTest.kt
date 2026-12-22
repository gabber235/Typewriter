package com.typewritermc.events

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlin.reflect.KClass

val EnginePartsTest by testSuite {
    test("parts share constructor dependencies and close them once in reverse creation order") {
        val closed = mutableListOf<String>()
        val source = provider(PartSource::class) { PartSource(closed) }
        val consumer = provider(PartConsumer::class) { PartConsumer(it.get(PartSource::class), closed) }
        EngineParts(listOf(source, consumer)).use { parts ->
            parts.get(PartConsumer::class).source shouldBe parts.get(PartSource::class)
            parts.of(PartSource::class).single() shouldBe parts.get(PartSource::class)
        }
        closed shouldBe listOf("consumer", "source")
    }

    test("constructor cycles and duplicate providers fail before arbitrary selection") {
        val cyclic = provider(PartConsumer::class) { dependencies -> dependencies.get(PartConsumer::class) }
        shouldThrow<IllegalStateException> { EngineParts(listOf(cyclic)).get(PartConsumer::class) }.message shouldBe
            "Engine part constructor cycle through ${PartConsumer::class.qualifiedName}"
        shouldThrow<IllegalStateException> { EngineParts(listOf(cyclic, cyclic)).get(PartConsumer::class) }.message shouldBe
            "Engine needs one provider for ${PartConsumer::class.qualifiedName}, found 2"
    }
}

private class PartSource(
    private val closed: MutableList<String>,
) : EnginePart,
    AutoCloseable {
    override fun close() {
        closed += "source"
    }
}

private class PartConsumer(
    val source: PartSource,
    private val closed: MutableList<String>,
) : EnginePart,
    AutoCloseable {
    override fun close() {
        closed += "consumer"
    }
}

private fun <T : EnginePart> provider(
    type: KClass<T>,
    build: (EnginePartDependencies) -> T,
) = object : EnginePartProvider {
    override val type = type
    override val binds = listOf(type)

    override fun create(dependencies: EnginePartDependencies) = build(dependencies)
}
