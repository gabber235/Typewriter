package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.SaidDefinition
import com.typewritermc.engine.values.testing.cancelableSaidEntry
import com.typewritermc.engine.values.testing.chainEdge
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.text
import com.typewritermc.events.Output
import com.typewritermc.events.Supplied
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.Var
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.chain.Presence
import com.typewritermc.formula.chain.ProducedOutput
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlin.reflect.typeOf

/** What the declared outputs and the published links together say a chain carries to each entry of a publication. */
val PublishedChainsTest by testSuite {
    val event = DeclaredOutput(EVENT, SaidDefinition.id.use())
    val refusal = DeclaredOutput(refusalOutput.name, RefusalDefinition.id.use())
    val said = eventOutput(Said::class).of(Said(protagonist("alex"), "hello"))

    fun entry(id: String) = ResourceIdentity<SequenceEntry>(ResourceId(id))

    fun PublishedChains.found(id: String): Map<Pair<String, DeclaredOutput>, Presence>? =
        at(entry(id))?.all?.mapKeys { (produced, _) -> (produced.producer.resource.value to produced.output) }

    test("an entry reads the event of every entry before it, and only sometimes one that a single way there gives") {
        val chains =
            FormulaPublication(
                saidEntry("chat"),
                cancelableSaidEntry("guard"),
                saidEntry("after chat"),
                saidEntry("join"),
                edges =
                    listOf(
                        chainEdge("chat", EventEntryFields.triggers, "after chat"),
                        chainEdge("after chat", EventEntryFields.triggers, "join"),
                        chainEdge("guard", CancelableEventEntryFields.triggers, "join"),
                    ),
            ).content().chains

        chains.found("chat") shouldBe emptyMap()
        // An event entry in the middle of a chain can also begin one itself, with nothing before it.
        chains.found("after chat") shouldBe mapOf(("chat" to event) to Presence.Sometimes)
        chains.found("join") shouldBe
            mapOf(
                ("chat" to event) to Presence.Sometimes,
                ("after chat" to event) to Presence.Sometimes,
                ("guard" to event) to Presence.Sometimes,
            )
    }

    test("only the refused links of an entry give its refusal") {
        val chains =
            FormulaPublication(
                saidEntry("chat"),
                cancelableSaidEntry("guard"),
                saidEntry("went on"),
                saidEntry("refused"),
                edges =
                    listOf(
                        chainEdge("chat", EventEntryFields.triggers, "went on"),
                        chainEdge("chat", EventEntryFields.refused, "refused"),
                        chainEdge("guard", CancelableEventEntryFields.refused, "refused"),
                    ),
            ).content().chains

        chains.found("went on")?.keys shouldBe setOf("chat" to event)
        chains.found("refused")?.keys shouldBe setOf("chat" to event, "chat" to refusal, "guard" to event, "guard" to refusal)
    }

    test("an output a producer declares itself is there beside those every such entry has") {
        val amount = DeclaredOutput("amount", int)
        val chains =
            FormulaPublication(
                saidEntry("chat"),
                saidEntry("reward"),
                edges = listOf(chainEdge("chat", EventEntryFields.triggers, "reward")),
                catalog = FixtureCatalog(dynamics = listOf(Amounts)),
            ).content().chains

        chains.at(entry("reward"))?.named("amount") shouldBe mapOf(ProducedOutput(entry("chat"), amount) to Presence.Sometimes)
    }

    test("an entry gives through the links it chose what the field those links are in declares") {
        val chains =
            FormulaPublication(
                saidEntry("chat"),
                saidEntry("went on"),
                saidEntry("refused"),
                saidEntry("no link of it"),
                edges =
                    listOf(
                        chainEdge("chat", EventEntryFields.triggers, "went on"),
                        chainEdge("chat", EventEntryFields.refused, "refused"),
                    ),
            ).content().chains
        val undeclared = Output<Int>("surprise", typeOf<Int>())
        val refused = refusalOutput.of(Refusal("The ferry is full", RefusalStage.Action))

        chains.requireGiven(entry("chat"), listOf(entry("went on")), listOf(said))
        chains.requireGiven(entry("chat"), listOf(entry("refused")), listOf(said, refused))
        listOf(
            "went on" to emptyList<Supplied<*>>(),
            "went on" to listOf(said, undeclared.of(3)),
            "went on" to listOf(said, refused),
            "refused" to listOf(said),
            "no link of it" to listOf(said),
            // An entry after a link nobody published could miss what its formulas always have, even when nothing is given.
            "no link of it" to emptyList<Supplied<*>>(),
        ).forEach { (target, given) ->
            shouldThrow<IllegalStateException> { chains.requireGiven(entry("chat"), listOf(entry(target)), given) }
        }
        // A link into an entry that is not published starts nothing.
        chains.requireGiven(entry("chat"), listOf(entry("removed")), listOf(said))
    }

    test("an entry begins a chain only when its type says it can") {
        val chains = FormulaPublication(saidEntry("chat"), definition("greeting", text, Var.Value("hello"))).content().chains

        chains.requireBeginning(entry("chat"))
        shouldThrow<IllegalStateException> { chains.requireBeginning(entry("greeting")) }
    }
}

/** Has every event entry give an amount on the links it goes on through. */
private object Amounts : DynamicProvider {
    override fun Dynamics.register() {
        produces(EventEntryFields.triggers) { field("amount", int) }
    }
}
