package com.typewritermc.formula.check

import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.FunctionReads
import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.WorldResource
import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.checkerResources
import com.typewritermc.formula.testing.function
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.npc
import com.typewritermc.formula.testing.nullable
import com.typewritermc.formula.testing.player
import com.typewritermc.formula.testing.problem
import com.typewritermc.formula.testing.refType
import com.typewritermc.formula.testing.shouldAnswer
import com.typewritermc.formula.testing.smithType
import com.typewritermc.formula.testing.type
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.TypeUse

/** Which server a formula asks what it reported, when it asks about a value that came from somewhere. */
val EngineOriginsTest by testSuite {
    val engine = EngineDefinition.id.use()
    val scan = ResourceId("scan")
    val event = EngineSlot.Of("event").slot

    fun reported(
        name: String,
        vararg parameters: Pair<String, TypeUse>,
    ) = listOf(
        FormulaFunction(
            name = name,
            typeParameters = emptyList(),
            signature =
                FunctionTypeTemplate(
                    context =
                        listOf(
                            FunctionParameterTemplate(name = "this", type = npc.toTemplate()),
                            FunctionParameterTemplate(name = "engine", type = engine.toTemplate()),
                        ),
                    parameters = parameters.map { (slot, type) -> FunctionParameterTemplate(name = slot, type = type.toTemplate()) },
                    result = int.toTemplate(),
                ),
            defaulted = emptySet(),
            reads = FunctionReads(reported = true),
        ) { error("The checker test world does not run providers.") },
    )

    val functions = mapOf("depth" to reported("depth"), "depthBeside" to reported("depthBeside", "other" to npc))

    fun world(vararg outputs: FormulaOutput): FormulaEnvironment {
        val resources = checkerResources.filterNot { it.name == "npc" } + WorldResource("scan", refType(smithType), id = scan)
        val base = CheckerWorld(resources)
        return object : FormulaEnvironment by base {
            override fun functions(name: String) = functions[name] ?: base.functions(name)

            override fun outputs() = outputs.toList()
        }
    }

    fun output(
        name: String,
        always: Boolean = true,
    ) = FormulaOutput(OutputName(scan, name), npc, always)

    val onEvent = function(context = listOf("event" to npc, "protagonist" to player), result = int)
    val inAudience = function(context = listOf("protagonist" to player), result = int)

    test("a formula of a chain can name the server it runs on, which never decides by itself where a value came from") {
        val inChain = function(context = listOf("engine" to engine), result = int)

        check("Npc(\"guard\").depth", inChain, world()).reads.engines.map { it.name } shouldBe listOf(EngineSlot.Local.slot)
        val chosen =
            check("found.depth(engine = engine)", function("found" to npc, context = listOf("engine" to engine), result = int), world())
        chosen shouldAnswer type(int)
        chosen.reads.engines.map { it.name } shouldBe listOf(EngineSlot.Local.slot)
        check("found.depth", function("found" to npc, context = listOf("engine" to engine), result = int), world()) shouldAnswer
            problem("formula_engine_ambiguous")
    }

    test("a value of the event asks the server the event came from, also through a `let`") {
        listOf(
            "event.depth",
            "let found = event\nfound.depth",
            "if let found = (event as? Npc) { found.depth } else { 0 }",
            "when (event) { is Npc -> event.depth\nelse -> 0 }",
        ).forEach { source ->
            val checked = check(source, onEvent, world())
            checked shouldAnswer type(int)
            checked.reads.reported shouldBe true
            checked.reads.engines.map { it.name } shouldBe listOf(event)
            checked.reads.context shouldBe setOf("event", event)
        }
    }

    test("what an entry gave asks the server it came from, even when the event came from another") {
        val block = output("block")
        val checked = check("scan.block.depth", onEvent, world(block))

        checked shouldAnswer type(int)
        checked.reads.engines.map { it.name } shouldBe listOf(EngineSlot.Of(block.slot.name).slot)
        checked.reads.outputs shouldBe setOf(block)
    }

    test("the server of an output that may be empty may be missing too") {
        val block = output("block").let { it.copy(type = nullable(it.type)) }
        val checked = check("scan.block?.depth", function(context = listOf("event" to npc), result = nullable(int)), world(block))

        checked shouldAnswer type(nullable(int))
        checked.reads.engines
            .single()
            .mayBeAbsent shouldBe true
    }

    test("two values from different servers need a choice, and either server can be named") {
        val block = world(output("block"))
        val ambiguous = check("event.depthBeside(other = scan.block)", onEvent, block)

        ambiguous shouldAnswer problem("formula_engine_ambiguous")
        listOf(
            "event.engine" to event,
            "scan.block.engine" to EngineSlot.Of(output("block").slot.name).slot,
            "engine" to EngineSlot.Local.slot,
        ).forEach { (written, slot) ->
            val chosen = check("event.depthBeside(other = scan.block, engine = $written)", onEvent, block)
            chosen shouldAnswer type(int)
            chosen.reads.engines.map { it.name } shouldBe listOf(slot)
        }
        check("let engine = event.engine\nevent.depthBeside(other = scan.block)", onEvent, block) shouldAnswer type(int)
    }

    test("a value written out asks this server only where no other one can be meant") {
        val made = "Npc(\"guard\").depth"

        val local = check(made, inAudience, world())
        local shouldAnswer type(int)
        local.reads.engines.map { it.name } shouldBe listOf(EngineSlot.Local.slot)
        check(made, onEvent, world()) shouldAnswer problem("formula_engine_ambiguous")
        check("Npc(\"guard\").depth(engine = engine)", onEvent, world()) shouldAnswer type(int)
    }

    test("a definition that runs nowhere has no server to ask") {
        check("Npc(\"guard\").depth", int, world()) shouldAnswer problem("formula_engine_unavailable")
        check("engine", engine, world()) shouldAnswer problem("formula_unknown_name")
        val given = function("at" to engine, result = int)
        check("Npc(\"guard\").depth(engine = at)", given, world()) shouldAnswer type(int)
    }

    test("a value whose origin cannot be told needs a choice") {
        val given = function("found" to npc, context = listOf("protagonist" to player), result = int)

        check("found.depth", given, world()) shouldAnswer problem("formula_engine_ambiguous")
        check("found.depth(engine = engine)", given, world()) shouldAnswer type(int)
    }

    test("a missing report can read as null") {
        check("event.depth.orNull ?: 3", onEvent, world()) shouldAnswer type(int)
    }

    test("the slot of an engine names the slot its value came through") {
        val name = output("a:b").slot.name

        EngineSlot.of(EngineSlot.Of(name).slot) shouldBe EngineSlot.Of(name)
        EngineSlot.of(EngineSlot.Local.slot) shouldBe EngineSlot.Local
        listOf("engine", "event", name).map(EngineSlot::of) shouldBe listOf(null, null, null)
    }
}
