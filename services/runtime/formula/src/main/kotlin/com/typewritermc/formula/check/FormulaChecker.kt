package com.typewritermc.formula.check

import com.typewritermc.discovery.LiteralName
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.parseExpression
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.FunctionTypeUse
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse

/**
 * What the checker asks the world. In the realm each answer is a tracked query, so what a formula read is recorded
 * with no extra work. The checker asks about one name at a time, so a formula depends on the names it uses, not on a
 * whole scope. A name with a stored reference goes through its id and never consults scope; only local names,
 * provider functions and catalog types stay text.
 */
interface FormulaEnvironment {
    fun resolve(use: TypeUse): Resolution<CheckedType>

    /** [use] with every alias replaced by the type it names, all through the use. A use with no alias comes back as is. */
    fun expand(use: TypeUse): TypeUse

    /** [definition]'s type before any argument is chosen: the fields that need no argument, and those that wait on one. */
    fun unappliedType(definition: TypeDefinitionId): Resolution<ResourceType>

    /** The resources [name] means at the innermost scope level that has it. Two or more is an ambiguity. */
    fun inScope(name: String): List<ResourceId>

    /** The resources [name] means in the imported book that goes by [book], or null when no imported book does. */
    fun inBook(
        book: String,
        name: String,
    ): List<ResourceId>? = null

    /** What the imported book that brings [target] in goes by, or null when [target] is in scope without an import. */
    fun bookOf(target: ResourceId): String? = null

    /** Every formula function called [name]: providers and core functions. */
    fun functions(name: String): List<FormulaFunction>

    /** What naming [target] gives, or null when it gives no type, which its own finding reports. */
    fun reference(target: ResourceId): ReferencedValue?

    /** Whether a formula gives the value of [target], or the one it starts with, so that it can follow what is stored. */
    fun isComputed(target: ResourceId): Boolean = false

    /** Code types with this source name, each with its extension. A content type's name is a reference to its Definition instead. */
    fun catalogTypeNamed(name: String): List<CatalogType>

    /** Every extension that declares a code type, as formulas qualify them. */
    fun extensions(): Set<ExtensionName>

    /** The type a `Definition<Type>` resource holds, or null when it holds no plain type. */
    fun typeValue(target: ResourceId): TypeUse?

    /** The variable that a value of [type] is a thing of, or null when it is no thing. It never looks at the fields of that thing. */
    fun thingOf(type: TypeUse): ResourceId? = null

    /** The reusable book that a value of [type] is a use of, or null when it is no use. */
    fun bookOfUse(type: TypeUse): ResourceId? = null

    /** The reusable book that has [target] in it, or null when it is in none. */
    fun reusedIn(target: ResourceId): ResourceId? = null

    /** What the formula stands in, when it stands in a place. */
    val standsIn: ResourceId? get() = null

    /** Whether the formula stands inside [book], where a name of it means what is in the same copy. */
    fun isInside(book: ResourceId): Boolean = false

    /** What the reusable [book] lets others see of each of its uses, by name. */
    fun shownOf(book: ResourceId): Map<String, List<ResourceId>> = emptyMap()

    /** Whether [id] is a content type that is gone. The checker treats it as its error type, with no finding of its own. */
    fun isMissing(id: TypeDefinitionId): Boolean

    /**
     * Every output a chain can bring along to where the formula runs. Asked for as a whole, since a name can also be that
     * of a field of one, and only once a name needs it.
     */
    fun outputs(): List<FormulaOutput> = emptyList()

    /** What creators call the resource [id], or null when it is gone or has no name. */
    fun nameOf(id: ResourceId): String? = null

    /** The type of what the changes of an entry keep as [output], or null when they keep nothing by that name. */
    fun keptType(output: OutputName): TypeUse? = null

    /** What is already known where the formula runs, since the condition it runs behind found it out. */
    fun known(): Map<ReadPart, TypeUse> = emptyMap()

    /** The name of every output [producer] declares, whether or not a chain brings it along to where the formula runs. */
    fun outputNames(producer: ResourceId): Set<String> = emptySet()

    /** The values formulas write out after [domain] and [name], as `minecraft.block`, or null when there are none. */
    fun literal(
        domain: String,
        name: String,
    ): LiteralName? = null
}

/**
 * The value an exported resource gives and the execution inputs that reading it requires. A variable that holds [fields]
 * gives the thing they belong to. [row] is what each of its stored rows is, or null when it stores nothing. One that is
 * [ofGame] is up to the game, so changes cannot write it. A reusable book [isBook]: its name is a type, that of its uses.
 */
data class ReferencedValue(
    val type: TypeUse,
    val context: Map<String, TypeUse> = emptyMap(),
    val row: TypeUse? = null,
    val fields: Map<String, TypeUse>? = null,
    val ofGame: Boolean = false,
    val isBook: Boolean = false,
) {
    /** Whether it has a value for each set of its keys, which overrides can change. */
    val stored: Boolean get() = row != null || ofGame
}

/**
 * One problem the checker found, at [span] of the source. It [needsInput] when it is that only some ways bring a value, which
 * an input can bring for certain.
 */
data class FormulaProblem(
    val span: TextSpan,
    val code: String,
    val message: String,
    val needsInput: Boolean = false,
)

/**
 * The inputs a formula needs. Stored data remains a runtime input even when its key has no context roles. [context] also
 * holds the slot of each of the [outputs] and [engines] it reads. With [reported] it reads what a server last reported.
 */
data class FormulaReads(
    val context: Set<String>,
    val providers: Set<String>,
    val stored: Boolean = false,
    val live: Boolean = false,
    val outputs: Set<FormulaOutput> = emptySet(),
    val engines: Set<FunctionParameterUse> = emptySet(),
    val reported: Boolean = false,
) {
    /** The slots the outputs and engines are read through, which no position declares itself. */
    val undeclaredSlots: List<FunctionParameterUse> get() = outputs.map { it.slot } + engines

    val isPure: Boolean get() = context.isEmpty() && !stored && !live && !reported

    companion object {
        val None: FormulaReads = FormulaReads(emptySet(), emptySet())
    }
}

/** What a name means, in the order the language looks it up. */
sealed interface NameMeaning {
    /** A `let`, a local function, or a lambda or local function parameter. */
    data object Local : NameMeaning

    /** A context parameter or parameter of the function the formula is the body of. */
    data object Parameter : NameMeaning

    /** A resource, through a stored reference; never through text. */
    data class Resource(
        val id: ResourceId,
    ) : NameMeaning

    /** What an entry gives a chain, or a field of it, through a stored reference; never through text. */
    data class Output(
        val name: OutputName,
    ) : NameMeaning

    /**
     * A stored reference a delete emptied, which with an [output] named what the deleted entry gave. Silent here: the
     * reference has its own finding.
     */
    data class Deleted(
        val text: String,
        val output: String? = null,
    ) : NameMeaning

    /** A case of the expected closed record, or of a `when` subject's. */
    data object Case : NameMeaning

    data object Provider : NameMeaning

    data object CatalogType : NameMeaning

    data object Unknown : NameMeaning
}

/**
 * What one name in the source means. For an unknown one, [member] is what the source reads of it, since the name can still
 * become that of a book. [name] is the name as looked up, without the backticks a quoted name is written
 * with, and [book] what the imported book it is written behind goes by. [candidates] are the resources scope offers for a name with no stored target, unbound or emptied, and [outputs]
 * what the entries before it offer for it, which binding reads; both stay empty for a name with a filled reference or a
 * local meaning. With a [key] nobody wrote it: it is what the variable named at [span] takes that key from.
 */
data class NameAnswer(
    val span: TextSpan,
    val name: String,
    val meaning: NameMeaning,
    val candidates: List<ResourceId>,
    val outputs: List<OutputName> = emptyList(),
    val key: String? = null,
    val book: String? = null,
    val member: String? = null,
) {
    /** The reference that binds this name, or null while nothing or more than one thing is offered for it. */
    val binding: StoredReference?
        get() =
            (candidates.map { StoredReference(span, it) } + outputs.map { StoredReference(span, it.producer, it.output, key) })
                .singleOrNull()
}

/**
 * A checked formula: the tree the interpreter runs, its type, its problems, what it reads and what its names mean. What
 * is given to it is [known] to be of these types once it was a condition and was met.
 */
data class CheckedFormula(
    val tree: CheckedExpression,
    /** Null when the formula has an error. */
    val type: TypeUse?,
    val problems: List<FormulaProblem>,
    val reads: FormulaReads,
    val names: List<NameAnswer>,
    val known: Map<ReadPart, TypeUse> = emptyMap(),
)

/**
 * Checks this formula as the body of [expected], the lowered type of the Var it sits in: the function's context and
 * parameters are in scope, and the body checks against its result.
 */
context(environment: FormulaEnvironment)
fun StoredFormula.check(expected: FunctionTypeUse): CheckedFormula =
    checkFormula(this, expected.context, expected.parameters, expected.result)

/**
 * Checks [formula] with [context] and [parameters] in scope against [result], or infers its type when [result] is
 * null. Never throws: what does not check becomes a problem at its span, and the rest keeps checking.
 */
context(environment: FormulaEnvironment)
fun checkFormula(
    formula: StoredFormula,
    context: List<FunctionParameterUse>,
    parameters: List<FunctionParameterUse>,
    result: TypeUse?,
): CheckedFormula {
    val parsed = parseExpression(formula.source)
    return Checker(environment, formula, context, parameters).run(parsed, result)
}
