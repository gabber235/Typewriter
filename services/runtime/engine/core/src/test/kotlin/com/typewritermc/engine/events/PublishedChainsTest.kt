package com.typewritermc.engine.events

import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.SaidDefinition
import com.typewritermc.engine.values.testing.cancelableSaidEntry
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.engine.values.testing.text
import com.typewritermc.events.Output
import com.typewritermc.events.Supplied
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.Var
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.chain.Presence
import com.typewritermc.formula.chain.ProducedOutput
import com.typewritermc.formula.chain.identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ValuePath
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
                saidEntry("chat", next = listOf("after chat")),
                cancelableSaidEntry("guard", next = listOf("join")),
                stepEntry("after chat", next = listOf("join")),
                stepEntry("join"),
            ).content().chains

        chains.found("chat") shouldBe emptyMap()
        chains.found("after chat") shouldBe mapOf(("chat" to event) to Presence.Always)
        chains.found("join") shouldBe
            mapOf(
                ("chat" to event) to Presence.Sometimes,
                ("guard" to event) to Presence.Sometimes,
            )
    }

    test("only the refused links of an entry give its refusal") {
        val chains =
            FormulaPublication(
                saidEntry("chat", next = listOf("went on"), refused = listOf("refused")),
                cancelableSaidEntry("guard", refused = listOf("refused")),
                stepEntry("went on"),
                stepEntry("refused"),
            ).content().chains

        chains.found("went on")?.keys shouldBe setOf("chat" to event)
        chains.found("refused")?.keys shouldBe setOf("chat" to event, "chat" to refusal, "guard" to event, "guard" to refusal)
    }

    test("an output a producer declares itself is there beside those every such entry has") {
        val amount = DeclaredOutput("amount", int)
        val chains =
            FormulaPublication(
                saidEntry("chat", next = listOf("reward")),
                stepEntry("reward"),
                catalog = FixtureCatalog(dynamics = listOf(Amounts)),
            ).content().chains

        chains.at(entry("reward"))?.named("amount") shouldBe mapOf(ProducedOutput(entry("chat"), amount) to Presence.Always)
    }

    test("an entry gives through its links what the field those links are in declares") {
        val chains =
            FormulaPublication(
                saidEntry("chat", next = listOf("went on"), refused = listOf("refused")),
                stepEntry("went on"),
                stepEntry("refused"),
            ).content().chains
        val undeclared = Output<Int>("surprise", typeOf<Int>())
        val refused = refusalOutput.of(Refusal("The ferry is full", RefusalStage.Action))
        val chat = entry("chat")

        fun given(vararg outputs: Supplied<*>) = outputs.associate { it.output.name to it.value }

        chains.requireGiven(chat, "triggers", given(said))
        chains.requireGiven(chat, "refused", given(said, refused))
        listOf(
            "triggers" to given(),
            "triggers" to given(said, undeclared.of(3)),
            "triggers" to given(said, refused),
            "refused" to given(said),
        ).forEach { (field, outputs) -> shouldThrow<IllegalStateException> { chains.requireGiven(chat, field, outputs) } }
    }

    test("an entry goes on only through links its publication has, each at the place it is stored") {
        val chat = saidEntry("chat", next = listOf("went on"), refused = listOf("refused"))
        val chains = FormulaPublication(chat, stepEntry("went on"), stepEntry("refused"), stepEntry("no link of it")).content().chains

        fun lead(
            field: String,
            item: Int,
            to: String,
        ) = chains.lead(
            entry("chat"),
            ValuePath.root
                .field(field)
                .item(ItemId(value = "native:$item"))
                .field("to"),
            entry(to),
        )

        lead("triggers", 0, "went on")?.to?.identity shouldBe entry("went on")
        lead("refused", 0, "refused")?.to?.identity shouldBe entry("refused")
        // An entry after a link nobody published could miss what its formulas always have.
        shouldThrow<IllegalStateException> { lead("triggers", 1, "no link of it") }
        // A link into an entry that is not published starts nothing.
        lead("triggers", 1, "removed") shouldBe null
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
