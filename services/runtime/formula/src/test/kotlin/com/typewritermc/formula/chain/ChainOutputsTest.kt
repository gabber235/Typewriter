package com.typewritermc.formula.chain

import com.typewritermc.elements.Entry
import com.typewritermc.formula.check.OutputLoss
import com.typewritermc.formula.check.OutputName
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.ResourceId
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind

/** Which outputs an entry can read, worked out from the links that lead to it. */
val ChainOutputsTest by testSuite {
    val text = ScalarKind.TEXT.use
    val location = DeclaredOutput("location", text)
    val refusal = DeclaredOutput("refusal", text)
    val removed = DeclaredOutput("removed", text)

    fun entry(id: String) = ResourceIdentity<Entry>(ResourceId(id))

    fun link(
        source: String,
        target: String,
        field: String = "triggers",
    ) = ChainLink(entry(source), field, entry(target))

    fun analyse(
        starts: Set<String>,
        links: Set<ChainLink>,
        vararg declared: Pair<Pair<String, String>, Set<DeclaredOutput>>,
        inputs: Map<String, Set<DeclaredOutput>> = emptyMap(),
        dropped: Map<Pair<String, String>, Map<OutputName, Boolean>> = emptyMap(),
    ): ChainOutputs {
        val outputs: Map<Pair<ResourceIdentity<*>, String>, Set<DeclaredOutput>> =
            declared.associate { (at, given) -> Pair(entry(at.first), at.second) to given }
        return ChainOutputs.analyse(
            links.flatMap { listOf(it.source, it.target) }.toSet() + starts.map(::entry),
            starts.mapTo(mutableSetOf(), ::entry),
            links,
            inputsOf = { inputs[it.resource.value].orEmpty() },
            droppedOf = { source, field -> dropped[Pair(source.resource.value, field)].orEmpty() },
        ) { source, field -> outputs[Pair(source, field)] ?: emptySet() }
    }

    fun always(vararg outputs: DeclaredOutput) = outputs.toSet()

    fun ChainOutputs.at(id: String) = at(entry(id))

    test("two producers of one output stay apart, and their shared name finds both") {
        val outputs =
            analyse(
                setOf("break"),
                setOf(link("break", "place"), link("place", "message")),
                ("break" to "triggers") to always(location),
                ("place" to "triggers") to always(location),
            )

        val both =
            mapOf(
                ProducedOutput(entry("break"), location) to Presence.Always,
                ProducedOutput(entry("place"), location) to Presence.Always,
            )
        outputs.at("message")?.all shouldBe both
        outputs.at("message")?.named("location") shouldBe both
        outputs.at("place")?.named("location") shouldBe mapOf(ProducedOutput(entry("break"), location) to Presence.Always)
    }

    test("at a join an output every path gives is certain, and one that only a branch gives is not") {
        val outputs =
            analyse(
                setOf("start"),
                setOf(
                    link("start", "crossing"),
                    link("crossing", "arrived"),
                    link("crossing", "stranded", field = "refused"),
                    link("arrived", "join"),
                    link("stranded", "join"),
                ),
                ("start" to "triggers") to always(location),
                ("crossing" to "triggers") to always(removed),
                ("crossing" to "refused") to always(refusal),
            )

        outputs.at("arrived")?.of(entry("crossing")) shouldBe mapOf(removed to Presence.Always)
        outputs.at("stranded")?.of(entry("crossing")) shouldBe mapOf(refusal to Presence.Always)
        outputs.at("join")?.of(entry("crossing")) shouldBe mapOf(removed to Presence.Sometimes, refusal to Presence.Sometimes)
        outputs.at("join")?.of(entry("start")) shouldBe mapOf(location to Presence.Always)
    }

    test("a loop does not promise on the first visit what only a later one has, and its other exit takes that back") {
        val outputs =
            analyse(
                setOf("start"),
                setOf(
                    link("start", "gate"),
                    link("gate", "again", field = "retry"),
                    link("again", "gate"),
                    link("gate", "done"),
                ),
                ("start" to "triggers") to always(location),
                ("gate" to "retry") to always(refusal),
                ("gate" to "triggers") to always(removed),
                ("again" to "triggers") to always(removed),
            )

        outputs.at("gate")?.of(entry("gate")) shouldBe mapOf(refusal to Presence.Sometimes)
        outputs.at("gate")?.of(entry("again")) shouldBe mapOf(removed to Presence.Sometimes)
        outputs.at("gate")?.of(entry("start")) shouldBe mapOf(location to Presence.Always)
        // Leaving through another link replaces what the gate gave on the way round.
        outputs.at("done")?.of(entry("gate")) shouldBe mapOf(removed to Presence.Always)
    }

    test("a chain that can also begin at an entry leaves nothing certain there") {
        val links = setOf(link("start", "middle"), link("middle", "end"))
        val declared = ("start" to "triggers") to always(location)

        analyse(setOf("start"), links, declared).at("end")?.of(entry("start")) shouldBe mapOf(location to Presence.Always)
        analyse(setOf("start", "middle"), links, declared).at("end")?.of(entry("start")) shouldBe mapOf(location to Presence.Sometimes)
    }

    test("links no chain can reach give nothing and take nothing away, and a cycle of its own is never reached") {
        val outputs =
            analyse(
                setOf("start"),
                setOf(link("start", "end"), link("orphan", "end"), link("left", "right"), link("right", "left")),
                ("start" to "triggers") to always(location),
                ("orphan" to "triggers") to always(refusal),
                ("left" to "triggers") to always(removed),
            )

        outputs.at("end")?.all shouldBe mapOf(ProducedOutput(entry("start"), location) to Presence.Always)
        outputs.at("orphan") shouldBe null
        outputs.at("left") shouldBe null
    }

    test("what changes dropped stays gone behind them, and may be gone where another way comes along") {
        val outputs =
            analyse(
                setOf("make"),
                setOf(
                    link("make", "disband"),
                    link("make", "keep"),
                    link("disband", "told"),
                    link("disband", "refused", "refused"),
                    link("told", "joined"),
                    link("keep", "joined"),
                    link("told", "make"),
                ),
                ("make" to "triggers") to always(location, removed),
                dropped = mapOf(("disband" to "triggers") to mapOf(OutputName(ResourceId("make"), "location") to true)),
            )

        fun lossAt(
            id: String,
            output: DeclaredOutput = location,
        ) = outputs.at(id)?.lossOf(ProducedOutput(entry("make"), output))
        val by = setOf(ResourceId("disband"))

        lossAt("told") shouldBe OutputLoss(by, certain = true)
        lossAt("joined") shouldBe OutputLoss(by, certain = false)
        lossAt("told", removed) shouldBe null
        lossAt("refused") shouldBe null
        // Whoever gave it gives another one on the next visit.
        lossAt("keep") shouldBe null
    }

    test("without its link an entry no longer has what the producer gave") {
        val declared = ("toll" to "triggers") to always(removed)
        val direct = link("start", "end")

        analyse(setOf("start"), setOf(direct, link("start", "toll"), link("toll", "end")), declared)
            .at("end")
            ?.of(entry("toll")) shouldBe mapOf(removed to Presence.Sometimes)
        analyse(setOf("start"), setOf(direct, link("start", "toll")), declared).at("end")?.all shouldBe emptyMap()
    }

    test("the changes of a step see what its action gave in place of what the entry gave before") {
        val outputs =
            analyse(
                setOf("start"),
                setOf(link("start", "gate"), link("gate", "gate", field = "retry")),
                ("gate" to "retry") to always(refusal),
            )

        outputs.at("gate")?.of(entry("gate")) shouldBe mapOf(refusal to Presence.Sometimes)
        outputs.at("gate")?.producing(entry("gate"), always(removed))?.of(entry("gate")) shouldBe mapOf(removed to Presence.Always)
    }

    val amount = DeclaredOutput("amount", text, input = "input-1")

    test("the inputs of an entry are certain there and after it, whichever link led to it") {
        val outputs =
            analyse(
                setOf("quest", "chest"),
                setOf(link("quest", "reward"), link("chest", "reward"), link("reward", "message")),
                ("quest" to "triggers") to always(location),
                inputs = mapOf("reward" to setOf(amount)),
            )

        outputs.at("reward")?.of(entry("reward")) shouldBe mapOf(amount to Presence.Always)
        outputs.at("message")?.of(entry("reward")) shouldBe mapOf(amount to Presence.Always)
    }

    test("a name means the input nearest to a formula, and what came before keeps its place under its entry") {
        val asked = DeclaredOutput("location", text, input = "input-1")
        val links = setOf(link("break", "place"), link("place", "message"))
        val declared = ("break" to "triggers") to always(location)
        val inputs = mapOf("place" to setOf(asked))

        val passed = analyse(setOf("break"), links, declared, inputs = inputs)
        passed.at("message")?.named("location") shouldBe mapOf(ProducedOutput(entry("place"), asked) to Presence.Always)
        passed.at("message")?.of(entry("break")) shouldBe mapOf(location to Presence.Always)

        // A way around the entry leaves the earlier one uncovered, so the bare name means either.
        val around = analyse(setOf("break"), links + link("break", "message"), declared, inputs = inputs)
        around.at("message")?.named("location") shouldBe
            mapOf(
                ProducedOutput(entry("break"), location) to Presence.Always,
                ProducedOutput(entry("place"), asked) to Presence.Sometimes,
            )
    }

    test("a protagonist an entry gives is the one its links and all behind it mean, and the one before keeps its place") {
        val protagonist = DeclaredOutput("protagonist", text)
        val outputs =
            analyse(
                setOf("start"),
                setOf(link("start", "each"), link("each", "greet")),
                ("start" to "triggers") to always(protagonist, location),
                ("each" to "triggers") to always(protagonist, location),
            )

        outputs.at("greet")?.named("protagonist")?.keys shouldBe setOf(ProducedOutput(entry("each"), protagonist))
        outputs
            .at("greet")
            ?.all
            ?.keys
            ?.filter { it.output == protagonist }
            ?.size shouldBe 2
        outputs.at("greet")?.named("location")?.size shouldBe 2
    }

    test("an entry keeps its inputs beside what it gives, and arriving again keeps what it gave before") {
        val outputs =
            analyse(
                setOf("start"),
                setOf(link("start", "gate"), link("gate", "gate"), link("gate", "done")),
                ("gate" to "triggers") to always(removed),
                inputs = mapOf("gate" to setOf(amount)),
            )

        outputs.at("gate")?.of(entry("gate")) shouldBe mapOf(removed to Presence.Sometimes, amount to Presence.Always)
        outputs.at("done")?.of(entry("gate")) shouldBe mapOf(removed to Presence.Always, amount to Presence.Always)
    }

    test("where nothing starts a chain yet, an entry reads the inputs before it, which a real chain does not take over") {
        val amount = DeclaredOutput("amount", text, input = "a")
        val inputs = mapOf("reward" to setOf(amount), "again" to setOf(amount))
        val links =
            setOf(link("reward", "behind"), link("reward", "join"), link("start", "join"), link("again", "loop"), link("loop", "again"))
        val outputs = analyse(setOf("start"), links, ("reward" to "triggers") to always(location), inputs = inputs)

        outputs.at("behind")?.all shouldBe mapOf(ProducedOutput(entry("reward"), amount) to Presence.Always)
        outputs.at("join")?.all shouldBe emptyMap()
        outputs.at("loop")?.all shouldBe mapOf(ProducedOutput(entry("again"), amount) to Presence.Always)
    }

    test("a loop that nothing starts yet gives what it asks for on every way out, in whichever order its links are read") {
        val links = listOf(link("take", "check"), link("check", "take"), link("take", "thank"), link("thank", "pay"))

        listOf(links, links.asReversed()).forEach { ordered ->
            val outputs = analyse(emptySet(), ordered.toSet(), inputs = mapOf("take" to setOf(amount)))

            listOf("take", "check", "thank", "pay").associateWith { outputs.at(it)?.all } shouldBe
                listOf("take", "check", "thank", "pay").associateWith { mapOf(ProducedOutput(entry("take"), amount) to Presence.Always) }
        }
    }
}
