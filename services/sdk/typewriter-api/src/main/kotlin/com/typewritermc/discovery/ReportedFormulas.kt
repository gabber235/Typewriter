package com.typewritermc.discovery

import com.typewritermc.formula.FormulaCall
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.FormulaFailureException
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.FunctionReads
import com.typewritermc.formula.RecordValue
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.stored.Because
import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeTemplate

/** The context slot a formula function takes the server it asks about through. */
private const val ENGINE_SLOT = "engine"

/** What a formula writes after a value to ask whether the server has it: `minecraft.block.creaking_heart.isOnServer`. */
private const val PRESENCE = "isOnServer"

/**
 * One formula function for each field of [facts], which is what a server says of a value of this key: `world.maxHeight` is
 * the height the selected server gave that world. A server that never reported, or does not have the value, gives no
 * value, while a field that server left empty reads as null. What a server says of itself is read from the server, as in
 * `event.engine.gameVersion`. Any other value also says whether the server has it.
 */
internal fun ReportedKey.functions(facts: TypeDefinition): List<FormulaFunction> {
    val fields = fieldsOf(facts).map { field(it, facts.id.template()) }
    return if (isOfServer || fields.any { it.name == PRESENCE }) fields else fields + presence()
}

private fun fieldsOf(facts: TypeDefinition): List<FieldDeclaration> =
    (facts.representation as? RepresentationTemplate.RecordWrapper)
        ?.value
        ?.fields
        ?.takeIf { facts.parameters.isEmpty() }
        .orEmpty()

private fun ReportedKey.field(
    field: FieldDeclaration,
    factType: TypeTemplate,
): FormulaFunction {
    val name = field.owner.name
    return asking(name, field.type, FunctionReads(reported = true)) { said ->
        val fact = said.fact ?: throw FormulaFailureException(FormulaFailure.NoValue(Because.Value))
        (fromKotlin(fact, factType) as RecordValue).fields[name]
    }
}

/** Whether the server has the value. One that never reported, or cannot tell, gives no value, since neither answer is known. */
private fun ReportedKey.presence(): FormulaFunction =
    asking(PRESENCE, ScalarKind.BOOLEAN.use.toTemplate(), FunctionReads(reported = true, presence = true)) { it.fact != null }

private fun ReportedKey.asking(
    name: String,
    result: TypeTemplate,
    reads: FunctionReads,
    answer: FormulaCall.(ReportedAnswer) -> Any?,
): FormulaFunction {
    val keyType = key.template()
    val engineType = EngineDefinition.id.template()
    val value = FunctionParameterTemplate(name = "this", type = keyType)
    val server = FunctionParameterTemplate(name = ENGINE_SLOT, type = engineType)
    return FormulaFunction(
        name = name,
        typeParameters = emptyList(),
        signature =
            FunctionTypeTemplate(
                context = if (isOfServer) listOf(value) else listOf(value, server),
                parameters = emptyList(),
                result = result,
            ),
        defaulted = emptySet(),
        reads = reads,
    ) { given ->
        val about = checkNotNull(intoKotlin(given.first(), keyType))
        val engine = intoKotlin(given.last(), engineType) as Engine
        answer(fact(this@asking, about, engine) ?: throw FormulaFailureException(FormulaFailure.NoValue(Because.Value)))
    }
}
