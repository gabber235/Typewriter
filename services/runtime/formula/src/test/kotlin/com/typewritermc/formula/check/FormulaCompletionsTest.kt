package com.typewritermc.formula.check

import com.typewritermc.discovery.LiteralName
import com.typewritermc.discovery.LiteralNames
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.WorldResource
import com.typewritermc.formula.testing.bind
import com.typewritermc.formula.testing.boolean
import com.typewritermc.formula.testing.checkerResources
import com.typewritermc.formula.testing.door
import com.typewritermc.formula.testing.function
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.item
import com.typewritermc.formula.testing.npc
import com.typewritermc.formula.testing.nullable
import com.typewritermc.formula.testing.player
import com.typewritermc.formula.testing.refType
import com.typewritermc.formula.testing.reward
import com.typewritermc.formula.testing.smithType
import com.typewritermc.formula.testing.string
import com.typewritermc.types.ResourceId
import com.typewritermc.types.named
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.collections.shouldNotContain
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.TypeUse

/** What a formula offers where the caret stands, which each source marks with `|`. */
val FormulaCompletionsTest by testSuite {
    val chat = ResourceId("chat")
    val crossing = ResourceId("crossing")
    val guard = ResourceId("guard")

    fun output(
        producer: ResourceId,
        name: String,
        type: TypeUse,
        always: Boolean = true,
    ) = FormulaOutput(OutputName(producer, name), type, always)

    /** The checker's world, where the chain passed the entries that give [outputs]. */
    fun passing(vararg outputs: FormulaOutput): CompletionWorld {
        val entries = listOf(chat, crossing, guard).map { WorldResource(it.value, refType(smithType), id = it) }
        return CompletionWorld(CheckerWorld(checkerResources + entries), outputs.toList())
    }

    val event = output(chat, "event", reward)
    val refusal = output(crossing, "refusal", nullable(item))
    val world = passing(event, refusal)

    fun offered(
        marked: String,
        expected: TypeUse? = null,
        within: CompletionWorld = world,
    ): List<FormulaCompletion> {
        val caret = marked.indexOf('|')
        val point = caretPoint(marked.removeRange(caret, caret + 1), caret) ?: return emptyList()
        val body = (expected as? TypeUse.FunctionWrapper)?.value
        val formula = bind(point.source, expected, within)
        return with(within) {
            formula.completions(
                point,
                context = body?.context.orEmpty(),
                parameters = body?.parameters.orEmpty(),
                result = if (body == null) expected else body.result,
            )
        }
    }

    fun labels(
        marked: String,
        expected: TypeUse? = null,
        within: CompletionWorld = world,
    ): List<String> = offered(marked, expected, within).map { it.label }

    test("a half written name completes to what scope has, saying its type and replacing the whole word") {
        offered("smi|") shouldBe
            listOf(FormulaCompletion("smith", CompletionKind.Value, shown(refType(smithType)), "smith", TextSpan(0, 3)))
        offered("1 + le|ve").single { it.label == "level" }.replace shouldBe TextSpan(4, 8)
        labels("|").shouldContainAll("smith", "level", "double", "Npc", "if")
        labels("twi|").shouldBeEmpty()
    }

    test("a local is offered where it is in reach, and hides what scope has under its name") {
        offered("let amount = 3\nam|").single() shouldBe
            FormulaCompletion("amount", CompletionKind.Local, "Int", "amount", TextSpan(15, 17))
        labels("am|").shouldBeEmpty()
        offered("lev|", function(context = listOf("level" to string), result = string)).single().detail shouldBe "String"
        labels("items.map { i| }").shouldContainAll("it", "items")
    }

    test("what fits where the caret stands comes first") {
        val argument = labels("double(|)")
        argument.shouldContainAll("level", "flag")
        withClue(argument) { (argument.indexOf("level") < argument.indexOf("flag")) shouldBe true }
        labels("|", boolean).let { (it.indexOf("flag") < it.indexOf("level")) shouldBe true }
        labels("Op|", door) shouldBe listOf("Open")
        labels("n|", int) shouldNotContain "null"
    }

    test("a member completes to the fields of what stands before it and to the functions that take it") {
        labels("smith.|").shouldContainAll("name", "mood", "home")
        offered("smith.home.na|").single { it.label == "name" } shouldBe
            FormulaCompletion("name", CompletionKind.Value, "String", "name", TextSpan(11, 13))
        labels("npc.|").shouldContainAll("name", "distanceTo", "heal")
        labels("npc.|") shouldNotContain "needsPlayer"
        labels("npc.|") shouldNotContain "level"
        labels("npc.dist|(npc)") shouldBe listOf("distanceTo")
        offered("level.dou|").single().detail shouldBe "Int"
        labels("nowhere.|").shouldBeEmpty()
    }

    test("a function says what it gives where its author wrote that down") {
        offered("items.firstO|").single().about shouldBe "The first item, or null when there is none."
        offered("doub|").single { it.label == "double" }.about shouldBe null
    }

    test("a member completes to the variables kept for what stands before it") {
        val coins = WorldResource("coins", int, keys = mapOf("protagonist" to player))
        val friendship = WorldResource("friendship", int, keys = mapOf("from" to player, "to" to player))
        val rank = WorldResource("rank", int, keys = mapOf("npc" to npc, "protagonist" to player))
        val kept = CompletionWorld(CheckerWorld(checkerResources + coins + friendship + rank), emptyList())
        val running = function(context = listOf("victim" to player), result = int)

        offered("victim.co|", running, kept).single() shouldBe
            FormulaCompletion("coins", CompletionKind.Value, "Int", "coins", TextSpan(7, 9))
        labels("victim.fri|", running, kept) shouldBe listOf("friendship")
        labels("victim.ra|", running, kept) shouldNotContain "rank"
        labels("npc.ra|", running, kept) shouldContain "rank"
        labels("npc.co|", running, kept) shouldNotContain "coins"
        for (names in listOf("victim", "protagonist")) {
            labels("coins.al|", function(context = listOf(names to player), result = int), kept) shouldBe listOf("all")
        }
    }

    test("an output completes by its name, after its entry, and to its fields") {
        offered("eve|").single() shouldBe FormulaCompletion("event", CompletionKind.Value, "Reward", "event", TextSpan(0, 3))
        labels("event.|").shouldContainAll("gold", "chest")
        labels("chat.|").shouldContainAll("event", "name")
        labels("chat.event.go|") shouldBe listOf("gold")
    }

    test("an output that needs its entry named completes to both names, found by either") {
        val twice = passing(event, output(guard, "event", reward))

        labels("eve|", within = twice) shouldBe listOf("chat.event", "guard.event")
        offered("cha|", within = twice).map { it.insert } shouldBe listOf("chat", "chat.event")
        val declared = function(context = listOf("event" to int), result = int)
        labels("eve|", declared) shouldBe listOf("event", "chat.event")
    }

    test("an output no formula can read is not offered") {
        val conflicting = passing(event.copy(others = listOf(npc)))

        labels("eve|", within = conflicting).shouldBeEmpty()
        labels("chat.eve|", within = conflicting).shouldBeEmpty()
    }

    test("a member of what may be null completes with the safe read it needs") {
        offered("crossing.refusal.is|").single() shouldBe
            FormulaCompletion("is_ok", CompletionKind.Value, "Boolean", "?.is_ok", TextSpan(16, 19))
        offered("crossing.refusal?.is|").single() shouldBe
            FormulaCompletion("is_ok", CompletionKind.Value, "Boolean", "is_ok", TextSpan(18, 20))
    }

    test("a name completes in the holes of a text and nowhere else in it") {
        labels("\"Hi \$smi|\"") shouldBe listOf("smith")
        labels("\"Hi \${smith.na|}\"") shouldContain "name"
        labels("\"Hi smi|\"").shouldBeEmpty()
        labels("\"\"\"\$smi|\"\"\"").shouldBeEmpty()
        // A hole without braces holds one name, so anything longer brings its own.
        val twice = passing(event, output(guard, "event", reward))
        offered("\"\$eve|\"", within = twice).map { it.insert } shouldBe listOf("{chat.event}", "{guard.event}")
    }

    test("a type position completes to types, never to an output or another value") {
        labels("let x: In| = 1\nx").shouldContainAll("Int", "IntRange")
        labels("let x: | = 1\nx").let {
            it.shouldContainAll("Npc", "Energy", "List")
            it shouldNotContain "event"
            it shouldNotContain "smith"
            it shouldNotContain "Shape"
        }
        labels("payment is Mo|") shouldBe listOf("Money")
        labels("formulaTest.Np|") shouldBe listOf("Npc")
    }

    test("a name with spaces is written between backticks, and completes from inside them") {
        val spaced = CompletionWorld(CheckerWorld(checkerResources + WorldResource("old mill", int)), emptyList())

        offered("old|", within = spaced).single().insert shouldBe "`old mill`"
        offered("`old m|", within = spaced).single() shouldBe
            FormulaCompletion("old mill", CompletionKind.Value, "Int", "`old mill`", TextSpan(0, 6))
        offered("\"\$old|\"", within = spaced).single().insert shouldBe "{`old mill`}"
    }

    test("a value written out by name completes one name at a time, and one that has to be quoted is") {
        val gem =
            LiteralName("mine", "gem", checkNotNull(item.named).definition) { written ->
                if (':' in written) written else "mine:$written"
            }
        val mine =
            CompletionWorld(CheckerWorld(), emptyList(), LiteralNames(listOf(gem))) {
                listOf("mine:ruby", "mine:red-ruby", "pack:ruby")
            }

        offered("mi|", within = mine).single { it.label == "mine.gem" }.insert shouldBe "mine.gem"
        offered("ge|", within = mine).map { it.label } shouldContain "mine.gem"
        labels("mine.|", within = mine) shouldContain "gem"
        offered("mine.gem.|", item, mine) shouldBe
            listOf(
                FormulaCompletion("pack:ruby", CompletionKind.Value, shown(item), "`pack:ruby`", TextSpan(9, 9)),
                FormulaCompletion("red-ruby", CompletionKind.Value, shown(item), "`red-ruby`", TextSpan(9, 9)),
                FormulaCompletion("ruby", CompletionKind.Value, shown(item), "ruby", TextSpan(9, 9)),
            )
        labels("mine.gem.pa|", within = mine) shouldBe listOf("pack:ruby")
        labels("mine.gem.mine|", within = mine) shouldBe listOf("red-ruby", "ruby")
        labels("mine.stone.|", within = mine).shouldBeEmpty()
    }

    test("a value written with numbers completes from its first digit, and as a whole wherever the caret stands in it") {
        val cut = LiteralName("mine", "cut", checkNotNull(item.named).definition) { it }
        val mine = CompletionWorld(CheckerWorld(), emptyList(), LiteralNames(listOf(cut))) { listOf("1.21.4", "1.21.10", "26.3") }
        val newest = FormulaCompletion("26.3", CompletionKind.Value, shown(item), "`26.3`", TextSpan(9, 10))

        offered("mine.cut.2|", within = mine) shouldBe listOf(newest)
        labels("mine.cut.1.21|", within = mine) shouldBe listOf("1.21.10", "1.21.4")
        labels("mine.cut.1.21.|", within = mine) shouldBe listOf("1.21.10", "1.21.4")
        labels("mine.cut.`1.21.1|", within = mine) shouldBe listOf("1.21.10")
        offered("mine.cut.2|6.3", within = mine) shouldBe listOf(newest.copy(replace = TextSpan(9, 13)))
        listOf("1.2|", "smith + 1.2|", "\"mine.cut.1|\"").forEach { withClue(it) { labels(it, within = mine).shouldBeEmpty() } }
    }

    test("a name that already means something hides the values written out under it") {
        val gem = LiteralName("smith", "gem", checkNotNull(item.named).definition) { it }
        val hidden = CompletionWorld(CheckerWorld(), emptyList(), LiteralNames(listOf(gem))) { listOf("ruby") }

        labels("smi|", within = hidden) shouldBe listOf("smith")
        labels("smith.|", within = hidden) shouldNotContain "gem"
        labels("smith.gem.|", within = hidden).shouldBeEmpty()
    }

    test("the server a formula runs on is offered where there is one, and after an event the one it came from") {
        val running = function(context = listOf("protagonist" to player), result = ENGINE)
        val observed = function(context = listOf("event" to reward), result = ENGINE)

        labels("eng|", running) shouldBe listOf("engine")
        labels("eng|", int).shouldBeEmpty()
        labels("event.eng|", observed) shouldBe listOf("engine")
        labels("event.gold.eng|", observed).shouldBeEmpty()
        labels("protagonist.eng|", running).shouldBeEmpty()
    }

    test("nothing is offered in a comment, a number, a name being declared or outside the text") {
        listOf("1 // smi|", "/* smi| */ 1", "12|", "let smi| = 1\n1").forEach { withClue(it) { labels(it).shouldBeEmpty() } }
        caretPoint("smith", 6) shouldBe null
        caretPoint("smith", -1) shouldBe null
    }
}

/** What the checker asks of [world] and what completion lists of it, with [outputs] of the entries the chain passed. */
private class CompletionWorld(
    private val world: CheckerWorld,
    private val outputs: List<FormulaOutput>,
    override val literals: LiteralNames = LiteralNames.NONE,
    private val values: (LiteralName) -> List<String> = { emptyList() },
) : FormulaEnvironment by world,
    FormulaNames by world {
    override fun outputs(): List<FormulaOutput> = outputs

    override fun nameOf(resource: ResourceId): String? = world.nameOf(resource)

    override fun literal(
        domain: String,
        name: String,
    ): LiteralName? = literals.find(domain, name)

    override fun literalValues(literal: LiteralName): List<String> = values(literal)
}
