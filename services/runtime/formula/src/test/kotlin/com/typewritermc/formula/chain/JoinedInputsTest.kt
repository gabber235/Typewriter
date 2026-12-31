package com.typewritermc.formula.chain

import com.typewritermc.elements.Entry
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.testkit.cases
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind
import kotlin.random.Random

private fun entry(id: String): ResourceIdentity<*> = ResourceIdentity<Entry>(ResourceId(id))

private fun link(
    source: String,
    target: String,
    field: String = "triggers",
) = ChainLink(entry(source), field, entry(target))

private fun input(entry: String) = ValueOrigin.Input(entry(entry))

/** Where an input goes so that an entry can read what only some ways bring. */
val JoinedInputsTest by testSuite {
    val location = DeclaredOutput("location", ScalarKind.TEXT.use)

    fun joined(
        reader: String,
        starts: Set<String>,
        vararg links: ChainLink,
        asking: Set<String> = emptySet(),
    ) = ChainOutputs
        .analyse(emptyList(), starts.mapTo(hashSetOf(), ::entry), links.toList(), { emptySet() }) { source, field ->
            if (source == entry("break") && field == "triggers") setOf(location) else emptySet()
        }.joining(ProducedOutput(entry("break"), location), entry(reader)) { it.resource.value in asking }

    test("the input goes where the ways come together, not where the value is read") {
        val links = arrayOf(link("break", "gate"), link("merchant", "gate"), link("gate", "walk"), link("walk", "reward"))
        val atGate = mapOf(link("break", "gate") to ValueOrigin.Producer, link("merchant", "gate") to ValueOrigin.Nowhere)

        joined("reward", setOf("break", "merchant"), *links) shouldBe JoinedInputs(input("gate"), mapOf(entry("gate") to atGate))
        joined("reward", setOf("break", "merchant"), *links, asking = setOf("gate")) shouldBe
            JoinedInputs(input("gate"), mapOf(entry("gate") to emptyMap()))
    }

    test("a second place where ways come together takes it from the first") {
        val links =
            arrayOf(link("break", "gate"), link("merchant", "gate"), link("gate", "reward"), link("break", "reward", field = "refused"))

        joined("reward", setOf("break", "merchant"), *links).asked[entry("reward")] shouldBe
            mapOf(link("gate", "reward") to input("gate"), link("break", "reward", field = "refused") to ValueOrigin.Nowhere)
    }

    test("in any chain, every entry then has the value for certain, and so has each link that fills it in") {
        val asked = DeclaredOutput("asked", ScalarKind.TEXT.use, "asked")
        val random = Random(20_261_227)
        var added = 0
        repeat(cases(4_000, 20_000)) {
            val names = List(random.nextInt(2, 9)) { "e$it" }
            val starts = names.filter { random.nextInt(4) == 0 }.toSet() + names.first()
            val links =
                List(random.nextInt(1, 14)) {
                    link(names.random(random), names.random(random), if (random.nextInt(4) == 0) "refused" else "triggers")
                }.filter { it.target.resource.value !in starts }.toSet()
            val producer = entry(names.random(random))
            val reader = entry(names.random(random))
            val isInput = random.nextInt(4) == 0
            val own = location.copy(input = "item".takeIf { isInput })

            fun analyse(asking: Set<ResourceIdentity<*>>) =
                ChainOutputs.analyse(
                    names.map(::entry),
                    starts.mapTo(hashSetOf(), ::entry),
                    links,
                    inputsOf = { at ->
                        listOfNotNull(
                            own.takeIf { isInput && at == producer },
                            asked.takeIf { at in asking },
                        ).toSet()
                    },
                ) { source, field -> if (!isInput && source == producer && field == "triggers") setOf(own) else emptySet() }
            val before = analyse(emptySet())
            if (own !in before.at(reader)?.of(producer).orEmpty()) return@repeat

            val found = before.joining(ProducedOutput(producer, own), reader)
            val after = analyse(found.asked.keys)

            fun isCertain(
                origin: ValueOrigin,
                here: AvailableOutputs?,
            ) = when (origin) {
                ValueOrigin.Producer -> here?.of(producer)?.get(own) == Presence.Always
                is ValueOrigin.Input -> here?.of(origin.entry)?.get(asked) == Presence.Always
                ValueOrigin.Nowhere -> false
            }
            isCertain(found.origin, after.at(reader)) shouldBe true
            found.asked.values.flatMap { it.entries }.filter { it.value != ValueOrigin.Nowhere }.forEach { (link, origin) ->
                val there = after.at(link.source)
                val going = if (isInput || link.source != producer) there else there?.producing(producer, setOf(own))
                isCertain(origin, going) shouldBe true
            }
            added += found.asked.size
        }
        (added > cases(200, 1_000)) shouldBe true
    }
}
