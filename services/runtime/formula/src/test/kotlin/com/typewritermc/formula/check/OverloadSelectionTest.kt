package com.typewritermc.formula.check

import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.testing.CheckAnswer
import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.WorldResource
import com.typewritermc.formula.testing.boolean
import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.checkerResources
import com.typewritermc.formula.testing.double
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.listType
import com.typewritermc.formula.testing.npc
import com.typewritermc.formula.testing.nullable
import com.typewritermc.formula.testing.problem
import com.typewritermc.formula.testing.row
import com.typewritermc.formula.testing.shouldAnswer
import com.typewritermc.formula.testing.string
import com.typewritermc.formula.testing.type
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.nullable
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeParameter
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse

// An Npc is an Entity and a Named, which are unrelated. Overloads answer different types, so the type of a call tells
// which one the checker picked.

private val entityId = TypeDefinitionId.qualified("formula-test", "Entity")
private val entity: TypeUse = entityId.use()
private val named: TypeUse = TypeDefinitionId.qualified("formula-test", "Named").use()

/** The type parameter `T` of every generic overload here; overloads of one name share its key. */
private val t = TypeTemplate.ParameterWrapper(ParameterKey(owner = TypeDefinitionId.qualified("formula-test", "overloads"), index = 0))

private fun listOfTemplate(item: TypeTemplate): TypeTemplate = StandardTypes.list.template(listOf(item))

/** One overload with [parameters], generic over `T` within [bounds] when those are given. */
private fun overload(
    name: String,
    receiver: TypeTemplate? = null,
    parameters: List<Pair<String, TypeTemplate>> = emptyList(),
    result: TypeTemplate,
    bounds: List<TypeUse>? = null,
): FormulaFunction =
    FormulaFunction(
        name = name,
        typeParameters =
            listOfNotNull(bounds?.let { TypeParameter(key = t.value, name = "T", bounds = it.map(TypeUse::toTemplate), derived = false) }),
        signature =
            FunctionTypeTemplate(
                context = listOfNotNull(receiver?.let { FunctionParameterTemplate(name = "this", type = it) }),
                parameters = parameters.map { (slot, type) -> FunctionParameterTemplate(name = slot, type = type) },
                result = result,
            ),
        defaulted = emptySet(),
    ) { error("The checker does not run providers.") }

private val INT_RESULT = int.toTemplate()
private val TEXT_RESULT = string.toTemplate()
private val ENTITY = entity.toTemplate()
private val NAMED = named.toTemplate()
private val NPC = npc.toTemplate()

private val overloads: Map<String, List<FormulaFunction>> =
    listOf(
        overload("greet", parameters = listOf("who" to ENTITY), result = INT_RESULT),
        overload("greet", parameters = listOf("who" to NPC), result = TEXT_RESULT),
        overload("serve", parameters = listOf("guest" to NPC, "times" to INT_RESULT), result = INT_RESULT),
        overload("meet", parameters = listOf("someone" to ENTITY), result = INT_RESULT),
        overload("meet", parameters = listOf("friend" to NPC), result = TEXT_RESULT),
        // An npc has a field of this name.
        overload("name", parameters = listOf("of" to NPC), result = INT_RESULT),
        overload("give", receiver = ENTITY, parameters = listOf("to" to ENTITY), result = INT_RESULT),
        overload("give", receiver = ENTITY, parameters = listOf("to" to NPC), result = TEXT_RESULT),
        overload("pair", parameters = listOf("a" to NPC, "b" to ENTITY), result = INT_RESULT),
        overload("pair", parameters = listOf("a" to ENTITY, "b" to NPC), result = TEXT_RESULT),
        overload("aid", receiver = NPC, parameters = listOf("of" to ENTITY), result = INT_RESULT),
        overload("aid", receiver = ENTITY, parameters = listOf("of" to NPC), result = TEXT_RESULT),
        overload("trade", receiver = NAMED, parameters = listOf("with" to NPC), result = INT_RESULT),
        overload("trade", receiver = ENTITY, parameters = listOf("with" to ENTITY), result = TEXT_RESULT),
        overload("read", parameters = listOf("from" to npc.nullable().toTemplate()), result = INT_RESULT),
        overload("read", parameters = listOf("from" to NPC), result = TEXT_RESULT),
        overload("dose", parameters = listOf("by" to INT_RESULT), result = INT_RESULT),
        overload("dose", parameters = listOf("by" to double.toTemplate()), result = TEXT_RESULT),
        overload("wave", receiver = t, result = INT_RESULT, bounds = listOf(entity)),
        overload("wave", receiver = ENTITY, result = TEXT_RESULT),
        overload("show", receiver = t, result = INT_RESULT, bounds = emptyList()),
        overload("show", receiver = ENTITY, result = TEXT_RESULT),
        overload("mark", receiver = t, result = INT_RESULT, bounds = emptyList()),
        overload("mark", receiver = t, result = TEXT_RESULT, bounds = listOf(entity)),
        overload("summon", receiver = t, result = INT_RESULT, bounds = listOf(entity)),
        overload("summon", receiver = NPC, result = TEXT_RESULT),
        overload("rally", receiver = t, result = INT_RESULT, bounds = listOf(entity)),
        overload("rally", receiver = NAMED, result = TEXT_RESULT),
        overload("tally", receiver = listOfTemplate(t), result = INT_RESULT, bounds = listOf(entity)),
        overload("tally", receiver = listOfTemplate(NPC), result = TEXT_RESULT),
        overload("keep", parameters = listOf("value" to t), result = INT_RESULT, bounds = emptyList()),
        overload("keep", parameters = listOf("value" to NPC), result = TEXT_RESULT),
        overload("moved", receiver = t, parameters = listOf("by" to INT_RESULT), result = t, bounds = listOf(entity)),
        overload("closest", parameters = listOf("of" to listOfTemplate(t)), result = t.nullable(), bounds = listOf(entity)),
        overload("spawned", result = t, bounds = listOf(entity)),
        overload("pick", parameters = listOf("a" to t, "b" to t), result = t, bounds = listOf(entity)),
        overload("pickOf", parameters = listOf("a" to t, "b" to t, "c" to t), result = t, bounds = listOf(entity)),
        overload("join", receiver = t, parameters = listOf("with" to t), result = t, bounds = listOf(entity)),
        overload("merge", parameters = listOf("a" to listOfTemplate(t), "b" to listOfTemplate(t)), result = t, bounds = listOf(entity)),
        overload("among", parameters = listOf("one" to t, "of" to listOfTemplate(t)), result = t, bounds = listOf(entity)),
        overload("enlist", receiver = listOfTemplate(t), parameters = listOf("one" to t), result = t, bounds = listOf(entity)),
        overload("duel", parameters = listOf("a" to t, "b" to t), result = INT_RESULT, bounds = listOf(entity)),
        overload("duel", parameters = listOf("a" to NPC, "b" to NPC), result = TEXT_RESULT),
    ).groupBy(FormulaFunction::name)

private val resources =
    checkerResources +
        listOf(
            WorldResource("someone", entity),
            WorldResource("perhaps", nullable(npc)),
            WorldResource("crew", listType(npc)),
            WorldResource("crowd", listType(entity)),
        )

private class OverloadWorld(
    private val world: FormulaEnvironment = CheckerWorld(resources),
) : FormulaEnvironment by world {
    override fun functions(name: String): List<FormulaFunction> = overloads[name] ?: world.functions(name)
}

val OverloadSelectionTest by testSuite {
    fun rows(
        name: String,
        vararg rows: Triple<String, TypeUse?, CheckAnswer>,
    ) = test(name) {
        for ((source, expected, answer) in rows) {
            withClue(source) { check(source, expected, OverloadWorld()) shouldAnswer answer }
        }
    }

    rows(
        "a dot fills the first regular parameter as well",
        row("npc.greet", null, type(string)),
        row("someone.greet()", null, type(int)),
        row("npc.pair(someone)", null, type(int)),
        row("perhaps?.greet", null, type(nullable(string))),
        row("npc.keep", null, type(string)),
        row("someone.keep", null, type(int)),
        row("npc.pick(someone)", null, type(entity)),
        row("npc.name", null, type(string)),
        row("name(npc)", null, type(int)),
        row("npc.pair", null, problem("formula_missing_argument")),
        row("npc.pair(a = someone)", null, problem("formula_unknown_parameter", at = 9..10)),
        row("npc.spawned", null, problem("formula_type_mismatch", at = 0..3)),
    )

    test("a dot whose value is not what the function takes first says where that value goes") {
        fun said(source: String) = check(source, null, OverloadWorld()).problems.first().message
        said("level.greet") shouldBe "The dot gives `greet` its first value, `who`, and this is a Int"
        said("level.serve(npc)") shouldBe "The dot gives `serve` its first value, `guest`, and this is a Int. Write `serve(npc, level)`"
    }

    rows(
        "the overload with the narrower regular argument wins",
        row("greet(npc)", null, type(string)),
        row("greet(who = npc)", null, type(string)),
        row("greet(someone)", null, type(int)),
        row("meet(npc)", null, type(string)), // what the parameters are called does not matter
        row("npc.give(npc)", null, type(string)),
        row("npc.give(someone)", null, type(int)),
        row("read(npc)", null, type(string)), // a type is narrower than the same type with null
    )

    rows(
        "arguments that pull two ways are ambiguous until one no longer fits",
        row("pair(npc, npc)", null, problem("formula_ambiguous_function")),
        row("pair(npc, someone)", null, type(int)),
        row("pair(someone, npc)", null, type(string)),
    )

    rows(
        "the receiver decides before the arguments do",
        row("npc.aid(npc)", null, type(int)),
        row("someone.aid(npc)", null, type(string)),
        row("npc.trade(npc)", null, problem("formula_ambiguous_function")), // neither receiver is narrower
    )

    rows(
        "a number literal still picks between arguments that are not narrower than one another",
        row("dose(3)", null, type(int)),
        row("dose(3.0)", null, type(string)),
    )

    rows(
        "a generic overload ranks by what it accepts, not by what this call made of it",
        row("npc.wave()", null, type(string)), // both take any Entity, and then the plain one wins
        row("npc.show()", null, type(string)),
        row("level.show()", null, type(int)),
        row("npc.mark()", null, type(string)), // the bound makes it narrower
        row("level.mark()", null, type(int)),
        row("npc.summon()", null, type(string)),
        row("someone.summon()", null, type(int)),
        row("npc.rally()", null, problem("formula_ambiguous_function")),
        row("[npc].tally()", null, type(string)),
        row("[someone].tally()", null, type(int)),
        row("keep(npc)", null, type(string)),
        row("keep(level)", null, type(int)),
    )

    rows(
        "a bounded type parameter keeps the type it was given",
        row("npc.moved(1)", null, type(npc)),
        row("npc.moved(1).name", null, type(string)),
        row("pet.moved(1)", null, problem("formula_type_bound")),
        row("closest([npc])", null, type(nullable(npc))),
        row("closest([npc])?.name", null, type(nullable(string))),
        row("spawned()", npc, type(npc)),
        row("spawned()", boolean, problem("formula_type_bound")),
        row("loudest([someone, npc])", null, type(entity)),
    )

    rows(
        "a wanted type outside the bound does not become the type parameter",
        row("loudest([npc])", named, type(named)), // an Npc is a Named, though a Named need not be an Entity
        row("closest([npc])", nullable(named), type(nullable(named))),
        row("loudest([npc])", entity, type(entity)),
        row("[loudest([npc])]", listType(named), type(listType(named))),
        row("loudest([npc])", int, problem("formula_type_mismatch")),
    )

    rows(
        "a type parameter becomes the widest type given for it, in whichever order the arguments are written",
        row("pick(someone, npc)", null, type(entity)),
        row("pick(npc, someone)", null, type(entity)),
        row("pick(b = someone, a = npc)", null, type(entity)),
        row("pickOf(npc, npc, someone)", null, type(entity)),
        row("pickOf(npc, someone, npc)", null, type(entity)),
        row("npc.join(someone)", null, type(entity)),
        row("perhaps?.join(someone)", null, type(nullable(entity))),
        row("merge([someone], [npc])", null, type(entity)),
        row("merge([npc], [someone])", null, type(entity)),
        row("among(npc, crowd)", null, type(entity)),
        row("among(of = crowd, one = npc)", null, type(entity)),
    )

    rows(
        "a wider argument does not make a call fit that cannot",
        row("pick(npc, someone)", npc, problem("formula_type_mismatch")),
        row("pick(npc, pet)", null, problem("formula_type_mismatch")),
        row("pick(pet, npc)", null, problem("formula_type_mismatch")),
        row("among(someone, crew)", null, problem("formula_type_mismatch")), // a list of Npc is no list of Entity
        row("among(of = crew, one = someone)", null, problem("formula_type_mismatch")),
        row("crew.enlist(someone)", null, problem("formula_type_mismatch")),
        row("merge(crew, crowd)", null, problem("formula_type_mismatch")),
    )

    rows(
        "the order of the arguments does not change which overload a call picks",
        row("duel(npc, npc)", null, type(string)),
        row("duel(npc, someone)", null, type(int)),
        row("duel(someone, npc)", null, type(int)),
    )
}
