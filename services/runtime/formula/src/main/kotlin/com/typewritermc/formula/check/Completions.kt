package com.typewritermc.formula.check

import com.typewritermc.discovery.LiteralName
import com.typewritermc.discovery.LiteralNames
import com.typewritermc.discovery.WrittenLiteral
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Name
import com.typewritermc.formula.syntax.parseChanges
import com.typewritermc.formula.syntax.parseExpression
import com.typewritermc.formula.syntax.writtenName
import com.typewritermc.types.ResourceId
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.called
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.function
import com.typewritermc.types.isInstantiable
import com.typewritermc.types.listedCases
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.TypeUse

// What a creator can write at the caret. Every offer is judged by the checker's own rules, so what is offered resolves
// once it is written: a name two things share is offered only in a form that tells them apart, or not at all.

/** How many completions one answer holds. A creator types on long before reading that many. */
private const val MAX_COMPLETIONS = 100

/**
 * The names a creator can choose from. Only completion lists them: a check asks [FormulaEnvironment] for one name at a
 * time, so a saved formula never depends on names it does not use.
 */
interface FormulaNames {
    /** Every name scope holds at any level, whatever it means there. */
    fun scopeNames(): Set<String>

    /** What every imported book goes by. */
    fun bookNames(): Set<String> = emptySet()

    /** Every name of the imported book that goes by [book]. */
    fun namesIn(book: String): Set<String> = emptySet()

    fun functionNames(): Set<String>

    fun typeNames(): Set<String>

    /** The name [resource] goes by where the formula sits, or null when it is out of scope. */
    fun nameOf(resource: ResourceId): String?

    /** The values formulas write out by name. */
    val literals: LiteralNames get() = LiteralNames.NONE

    /** How to write out in full every value of [literal] some server has or says of itself, or nothing where none does. */
    fun literalValues(literal: LiteralName): List<String> = emptyList()
}

/** What a completion names, in the order equally fitting ones are offered. */
enum class CompletionKind { Local, Value, Function, Type, Keyword }

/**
 * One thing to write at the caret: [insert] takes the place of [replace], [detail] says its type and [about] what it is
 * for.
 */
data class FormulaCompletion(
    val label: String,
    val kind: CompletionKind,
    val detail: String?,
    val insert: String,
    val replace: TextSpan,
    val about: String? = null,
)

/**
 * What can be written at [point], best first. This formula holds the source of [point], bound as a commit would bind
 * it. It sits where [context] and [parameters] are in scope and [result] is wanted, and with [writable] it changes those
 * resources instead of giving a value.
 */
context(environment: FormulaEnvironment, names: FormulaNames)
fun StoredFormula.completions(
    point: CaretPoint,
    context: List<FunctionParameterUse>,
    parameters: List<FunctionParameterUse>,
    result: TypeUse?,
    writable: Set<ResourceId>? = null,
): List<FormulaCompletion> {
    val caret = Caret(point.at, names.literals.domains)
    val checker = Checker(environment, this, context, parameters, writable, caret)
    if (writable == null) checker.run(parseExpression(source), result) else checker.run(parseChanges(source), CHANGE_UNIT)
    val offers = with(checker) { offersAt(caret.place ?: return emptyList(), caret.expected, names, point.inShortHole) }
    return offers
        .filter { offer -> offer.words.any { it.startsWith(point.typed, ignoreCase = true) } }
        .map { offer -> offer to checker.fitsAny(offer, caret.expected) }
        .sortedWith(compareBy({ (_, fits) -> !fits }, { (offer, _) -> offer.kind }, { (offer, _) -> offer.label }))
        .take(MAX_COMPLETIONS)
        .map { (offer, _) -> offer.at(point) }
}

/**
 * Something to write: [written] is how the source writes it, [type] what it reads as, and [words] what a creator may
 * start typing to mean it. [throughNull] marks a member of what may be null, which only `?.` reads.
 */
private data class Offer(
    val label: String,
    val kind: CompletionKind,
    val type: TypeUse?,
    val detail: String? = type?.let(::shown),
    val written: String = writtenName(label),
    val words: List<String> = listOf(label),
    val throughNull: Boolean = false,
    val about: String? = null,
) {
    fun at(point: CaretPoint): FormulaCompletion {
        val dot = point.dot
        return when {
            throughNull && dot != null -> {
                FormulaCompletion(label, kind, detail, "?.$written", TextSpan(dot, point.word.end), about)
            }

            // A hole without braces ends where a plain name does.
            point.inShortHole && (written != label || '.' in written) -> {
                FormulaCompletion(label, kind, detail, "{$written}", point.word, about)
            }

            else -> {
                FormulaCompletion(label, kind, detail, written, point.word, about)
            }
        }
    }
}

private fun Checker.fitsAny(
    offer: Offer,
    expected: Set<TypeUse>,
): Boolean {
    val type = offer.type ?: return expected.isEmpty()
    return expected.isEmpty() || expected.any { fits(type, it) || type.function?.let { called -> fits(called.result, it) } == true }
}

private fun Checker.offersAt(
    place: CaretPlace,
    expected: Set<TypeUse>,
    names: FormulaNames,
    inShortHole: Boolean,
): List<Offer> =
    when (place) {
        is CaretPlace.Value -> ValueOffers(this, place.scope, expected, names).all(keywords = !inShortHole)
        is CaretPlace.Member -> memberOffers(place, names)
        is CaretPlace.InBook -> bookOffers(place, names)
        is CaretPlace.Written -> writtenOffers(place, names)
        is CaretPlace.Type -> typeOffers(place.cases, names)
        is CaretPlace.QualifiedType -> qualifiedTypeOffers(place.qualifier, names)
    }

/** What a name can mean where a value may stand, in the order [lookup] finds it. */
private class ValueOffers(
    private val checker: Checker,
    private val scope: Scope,
    private val expected: Set<TypeUse>,
    private val names: FormulaNames,
) {
    private val environment = checker.environment
    private val locals = scope.names - SUBJECT
    private val cases = expected.flatMap { checker.caseOffers(it) }.distinct()
    private val eventFields =
        scope
            .find(EVENT_SLOT)
            ?.takeIf { it.isContext }
            ?.type
            ?.let(checker::eventFields)
            .orEmpty() - locals
    private val taken = locals + eventFields.keys + cases.map { it.label }

    fun all(keywords: Boolean): List<Offer> =
        localOffers() + eventFieldOffers() + cases + resourceOffers() + bookOffers() + outputOffers() + engineOffers() + functionOffers() +
            constructorOffers() +
            familyOffers() + if (keywords) keywordOffers() else emptyList()

    private fun localOffers(): List<Offer> =
        locals.mapNotNull { name ->
            val bound = scope.find(name) ?: return@mapNotNull null
            val type = scope.known(ReadPart.given(name)) ?: bound.type
            Offer(name, if (bound.meaning == NameMeaning.Local) CompletionKind.Local else CompletionKind.Value, type)
        }

    private fun eventFieldOffers(): List<Offer> = eventFields.map { (name, type) -> Offer(name, CompletionKind.Value, type) }

    /** How many things a commit could bind [name] to. It binds only where there is one, which then wins from a function. */
    private fun bindings(name: String): Int = environment.inScope(name).size + checker.outputsNamed(name).size

    private fun resourceOffers(): List<Offer> =
        (names.scopeNames() - taken).filter { bindings(it) == 1 }.mapNotNull { name ->
            environment.inScope(name).singleOrNull()?.let { checker.resourceOffer(name, it) }
        }

    /** Each imported book by its name, and behind it what several books have under one name. */
    private fun bookOffers(): List<Offer> {
        val shared = (names.scopeNames() - taken).filter { environment.inScope(it).size > 1 }
        return names.bookNames().filter(::isFree).flatMap { book ->
            val written = writtenName(book)
            listOf(Offer(book, CompletionKind.Value, type = null, detail = "Book")) +
                shared.mapNotNull { name ->
                    val target = environment.inBook(book, name)?.singleOrNull() ?: return@mapNotNull null
                    checker.resourceOffer(name, target)?.copy(
                        label = "$book.$name",
                        written = "$written.${writtenName(name)}",
                        words = listOf(book, name),
                    )
                }
        }
    }

    /** Each output by its name where that means one thing, and after its entry elsewhere. */
    private fun outputOffers(): List<Offer> =
        checker.outputs.filter { it.isReadable }.mapNotNull { output ->
            val name = output.called
            val typed = checker.typed(output)
            if (typed.loss != null) return@mapNotNull null
            val type = checker.normalize(typed.type)
            if (output.isKept && type.nonNull() is TypeUse.FunctionWrapper) return@mapNotNull null
            if (!output.isCovered && name !in taken && bindings(name) == 1) return@mapNotNull Offer(name, CompletionKind.Value, type)
            val entry = entryNamed(output) ?: return@mapNotNull null
            Offer(
                label = "$entry.$name",
                kind = CompletionKind.Value,
                type = type,
                written = "${writtenName(entry)}.${writtenName(name)}",
                words = listOf(entry, name),
            )
        }

    /** The name that reaches the entry giving [output], or null when none does or a field of the entry hides the output. */
    private fun entryNamed(output: FormulaOutput): String? {
        val producer = output.name.producer
        val entry = names.nameOf(producer) ?: return null
        val reached = entry !in taken && bindings(entry) == 1 && environment.inScope(entry) == listOf(producer)
        val fields = environment.reference(producer)?.let { checker.fieldsOf(it.type) }.orEmpty()
        return entry.takeIf { reached && output.called !in fields }
    }

    private fun isFree(name: String): Boolean = name !in taken && !checker.isNamed(name, scope)

    private fun engineOffers(): List<Offer> =
        if (checker.hasEngine && isFree(ENGINE_NAME)) listOf(Offer(ENGINE_NAME, CompletionKind.Value, ENGINE)) else emptyList()

    /** Each family of values written out by name, found by its own name and by the one before it. */
    private fun familyOffers(): List<Offer> =
        names.literals.all.filter { isFree(it.domain) }.map { family ->
            val path = "${writtenName(family.domain)}.${writtenName(family.name)}"
            familyOffer(family, "${family.domain}.${family.name}").copy(written = path, words = listOf(family.domain, family.name))
        }

    private fun functionOffers(): List<Offer> =
        (names.functionNames() - taken).filter { bindings(it) != 1 }.mapNotNull { name ->
            val function = checker.usable(name).firstOrNull { it.signature.context.all(::fillsFromScope) } ?: return@mapNotNull null
            checker.functionOffer(name, function, emptyMap())
        }

    /** Whether a call that says nothing about this [slot] fills it with what is called like it here. */
    private fun fillsFromScope(slot: FunctionParameterTemplate): Boolean {
        val type = slot.type.applied(emptyMap()) ?: return false
        val span = TextSpan(0, 0)
        val asked = checker.forked { checker.keyHere(Name(slot.name, span), type, Name(slot.name, span), scope) }
        return asked.problems.isEmpty() || asked.names.any { it.binding != null }
    }

    /** The types a value of which is built by calling them, and every type where a type is itself the value wanted. */
    private fun constructorOffers(): List<Offer> {
        val wantsType = TYPE_VALUE in expected.map { it.nonNull() }
        val free = { name: String -> name !in taken && bindings(name) != 1 && environment.functions(name).isEmpty() }
        val declared =
            names.typeNames().filter(free).flatMap { checker.catalogTypeOffers(it) }.filter { (_, type) ->
                wantsType || checker.isConstructible(type)
            }
        val scalars = if (wantsType) writtenTypes.filter { free(it) && builtinType(it) != null }.map(::typeOffer) else emptyList()
        return scalars + declared.map { (offer, type) -> offer.copy(type = if (wantsType) TYPE_VALUE else type) }
    }

    private fun keywordOffers(): List<Offer> {
        val constants = listOf("true" to BOOLEAN, "false" to BOOLEAN, "not" to BOOLEAN, "null" to NULL)
        return listOf("if", "when").map { keywordOffer(it, null) } +
            constants.map { (word, type) -> keywordOffer(word, type) }.filter { checker.fitsAny(it, expected) }
    }

    private fun keywordOffer(
        word: String,
        type: TypeUse?,
    ) = Offer(word, CompletionKind.Keyword, type, detail = null, written = word)
}

/** What the book before the dot holds under a name of its own. */
private fun Checker.bookOffers(
    place: CaretPlace.InBook,
    names: FormulaNames,
): List<Offer> =
    names
        .namesIn(place.book)
        .mapNotNull { name -> environment.inBook(place.book, name)?.singleOrNull()?.let { resourceOffer(name, it) } }
        .filter { !place.wantsType || it.kind == CompletionKind.Type }

private fun Checker.resourceOffer(
    name: String,
    target: ResourceId,
): Offer? {
    val type = environment.reference(target)?.let { normalize(it.type) }?.takeUnless { it == ERROR } ?: return null
    if (type != TYPE_VALUE) return Offer(name, CompletionKind.Value, type)
    return heldTypeOffer(name, target)
}

/** The type the resource [target] holds, or null when it holds none a formula can name. */
private fun Checker.heldTypeOffer(
    name: String,
    target: ResourceId,
): Offer? {
    val held = environment.typeValue(target)?.let(::normalize)?.takeUnless { it == ERROR } ?: return null
    return Offer(name, CompletionKind.Type, held, detail = null)
}

private fun typeOffer(name: String) = Offer(name, CompletionKind.Type, TYPE_VALUE, detail = null, written = name)

/** The cases of the closed record [type], which a bare name means where one is wanted. */
private fun Checker.caseOffers(type: TypeUse): List<Offer> {
    val owner = type.nonNull()
    if (owner == ERROR) return emptyList()
    return schema(owner)?.representation?.listedCases().orEmpty().mapNotNull { case ->
        case.called?.let { Offer(it, CompletionKind.Value, case.type.use, detail = shown(owner)) }
    }
}

private fun familyOffer(
    family: LiteralName,
    label: String,
) = Offer(label, CompletionKind.Type, family.type.use())

/** The families of values after the first name of one, beside the types of an extension of that name, or the values of a family. */
private fun Checker.writtenOffers(
    place: CaretPlace.Written,
    names: FormulaNames,
): List<Offer> {
    if (place.family == null) {
        val families = names.literals.all.filter { it.domain == place.domain }
        return families.map { familyOffer(it, it.name) } + qualifiedTypeOffers(listOf(place.domain), names)
    }
    val family = names.literals.find(place.domain, place.family) ?: return emptyList()
    return names.literalValues(family).mapNotNull { full ->
        family.shortened(full)?.let { Offer(it, CompletionKind.Value, family.type.use(), words = listOf(it, full).distinct()) }
    }
}

/** The shortest way to write out the value [full] names, which leaves out a namespace that goes without saying. Null for none. */
private fun LiteralName.shortened(full: String): String? {
    val value = read(full) as? WrittenLiteral.Value ?: return null
    return full.substringAfter(':').takeIf { read(it) == value } ?: full
}

/** The formula functions called [name] that can run here: changes run in the realm, which has no live values. */
private fun Checker.usable(name: String): List<FormulaFunction> = environment.functions(name).filter { writable == null || it.live == null }

private fun Checker.functionOffer(
    name: String,
    function: FormulaFunction,
    solved: Map<ParameterKey, TypeUse>,
    isDotted: Boolean = false,
): Offer {
    val result = function.signature.result.applied(solved)
    // A dot gives the first of all it takes, which is a context slot when there is one.
    val given = if (isDotted && function.signature.context.isEmpty()) 1 else 0
    val asked = function.signature.parameters.drop(given)
    val parameters =
        asked.joinToString { slot ->
            slot.type.applied(solved)?.let { "${slot.name}: ${shown(it)}" } ?: slot.name
        }
    val type = result?.let(::shown)
    val detail = if (asked.isEmpty()) type else listOfNotNull("($parameters)", type).joinToString(" -> ")
    return Offer(name, CompletionKind.Function, result, detail, about = function.about)
}

/**
 * The fields of what stands before the dot, what it gives a chain when it is an entry, the variables kept for it and the
 * functions that take it.
 */
private fun Checker.memberOffers(
    place: CaretPlace.Member,
    names: FormulaNames,
): List<Offer> {
    val target = place.target
    val throughNull = target.type.isNullable && !place.safe
    // `.name` alone reads a value nothing is written for, so there is nowhere to put a safe read.
    val unwritten = target.span.start == target.span.end
    if (target.type == ERROR || (throughNull && unwritten)) return emptyList()
    val receiver = target.type.nonNull()
    val fields = fieldsOf(receiver).map { (name, type) -> Offer(name, CompletionKind.Value, type) }
    val shown =
        environment.bookOfUse(receiver)?.let(environment::shownOf).orEmpty().mapNotNull { (name, entries) ->
            entries.singleOrNull()?.let { resourceOffer(name, it) }
        }
    val known = (fields + shown).mapTo(hashSetOf()) { it.label }
    val given =
        (target as? ResourceRead)
            ?.let { entry -> outputs.filter { it.name.producer == entry.id && it.isReadable && it.called !in known } }
            .orEmpty()
            .map { Offer(it.called, CompletionKind.Value, normalize(it.slot.type)) }
    known += given.map { it.label }
    val engine =
        engineMember(target, Name(ENGINE_NAME, target.span), place.scope, target.span)
            ?.takeIf { ENGINE_NAME !in known }
            ?.let { Offer(ENGINE_NAME, CompletionKind.Value, it.type) }
    if (engine != null) known += ENGINE_NAME
    val kept = (names.scopeNames() - known).mapNotNull { name -> keptOffer(name, receiver) }
    known += kept.map { it.label }
    val rows = everyRowOffer(target)?.takeIf { ALL !in known }
    val asked = if (keeps(target)) ReadAs.entries.map { askedOffer(it, target.type) } else emptyList()
    val functions = (names.functionNames() - known).mapNotNull { name -> takingOffer(name, receiver) }
    return (fields + shown + given + listOfNotNull(engine) + kept + functions).map { it.copy(throughNull = throughNull) } + asked +
        listOfNotNull(rows)
}

/** Asking a variable that holds a [type] for one value of it. */
private fun askedOffer(
    asked: ReadAs,
    type: TypeUse,
) = Offer(asked.word, CompletionKind.Value, if (asked == ReadAs.OVERRIDDEN) type.orNull() else type)

/** The one variable or Definition called [name] that takes a [receiver] before its dot. */
private fun Checker.keptOffer(
    name: String,
    receiver: TypeUse,
): Offer? =
    environment
        .inScope(name)
        .filter { takesFirst(it, receiver) }
        .singleOrNull()
        ?.let { resourceOffer(name, it) }

/** Every stored row of [target] when that is a variable. */
private fun Checker.everyRowOffer(target: CheckedExpression): Offer? {
    val row = (target as? ResourceRead)?.takeIf { it.use == null }?.let { environment.reference(it.id)?.row } ?: return null
    return Offer(ALL, CompletionKind.Value, StandardTypes.list.use(listOf(normalize(row))))
}

/** The first function called [name] that takes a [receiver] before its dot. */
private fun Checker.takingOffer(
    name: String,
    receiver: TypeUse,
): Offer? =
    usable(name).firstNotNullOfOrNull { function ->
        solvedBefore(function, receiver)?.let { functionOffer(name, function, it, isDotted = true) }
    }

/** What a [receiver] before the dot makes of the type parameters of [function], or null when it does not take one. */
internal fun Checker.solvedBefore(
    function: FormulaFunction,
    receiver: TypeUse,
): Map<ParameterKey, TypeUse>? {
    val slot = function.callSignature.slots.firstOrNull() ?: return null
    val solved = mutableMapOf<ParameterKey, TypeUse>()
    val takes =
        unify(slot.type, receiver, solved) &&
            function.typeParameters.all { parameter ->
                solved[parameter.key]?.let { actual -> parameter.bounds.all { meets(actual, it, solved) } } ?: true
            }
    return solved.takeIf { takes }
}

/** Every field a formula reads of a value of [type], through references, by name. */
private fun Checker.fieldsOf(type: TypeUse): Map<String, TypeUse> {
    val record = recordBehind(normalize(type))
    if (record == ERROR) return emptyMap()
    thingParts(record)?.let { parts -> return parts.mapValues { (_, part) -> part.type } }
    val open = definitionBehind(record)
    val fields =
        if (open == null) {
            schema(record)?.fields.orEmpty()
        } else {
            (environment.unappliedType(open) as? Resolution.Ready)?.value?.knownFields.orEmpty()
        }
    return fields.associate { it.key to normalize(readType(it.type)) }
}

/** A type that the [resource] called [name] holds: that of a [thing] when it is a variable with fields, else the one that is its value. */
data class HeldType(
    val name: String,
    val resource: ResourceId,
    val thing: TypeUse?,
)

/** The types resources hold, each under a name that means one of them alone. */
context(environment: FormulaEnvironment, names: FormulaNames)
fun heldTypes(): List<HeldType> =
    names.scopeNames().mapNotNull { name ->
        val target = environment.inScope(name).singleOrNull() ?: return@mapNotNull null
        val value = environment.reference(target) ?: return@mapNotNull null
        when {
            value.fields != null || value.isBook -> HeldType(name, target, value.type)
            value.type == TYPE_VALUE && environment.typeValue(target) != null -> HeldType(name, target, thing = null)
            else -> null
        }
    }

/** What a written type can name: a case of [cases], a type every formula knows, a code type or one a resource holds. */
private fun Checker.typeOffers(
    cases: TypeUse?,
    names: FormulaNames,
): List<Offer> {
    val own = cases?.let { caseOffers(it) }.orEmpty().map { it.copy(kind = CompletionKind.Type) }
    val held =
        context(environment, names) { heldTypes() }.mapNotNull { (name, target, thing) ->
            if (thing == null) heldTypeOffer(name, target) else Offer(name, CompletionKind.Type, normalize(thing), detail = null)
        }
    val named = (own + held).mapTo(hashSetOf()) { it.label }
    val written = (writtenTypes - named).map(::typeOffer)
    named += writtenTypes
    return own + held + written + (names.typeNames() - named).flatMap { catalogTypeOffers(it) }.map { (offer, _) -> offer }
}

/** The code types called [name], each with its type: by name alone when there is one, and after its extension otherwise. */
private fun Checker.catalogTypeOffers(name: String): List<Pair<Offer, TypeUse>> {
    val types = environment.catalogTypeNamed(name)
    val alone = types.singleOrNull()
    if (alone != null) return listOf(typeOffer(name) to alone.type)
    val every = environment.extensions()
    return types.groupBy { it.extension }.values.mapNotNull { it.singleOrNull() }.map { declared ->
        val qualified = "${shortest(declared.extension, every)}.$name"
        typeOffer(qualified).copy(words = listOf(name, qualified)) to declared.type
    }
}

private fun Checker.qualifiedTypeOffers(
    qualifier: List<String>,
    names: FormulaNames,
): List<Offer> {
    val extension = environment.extensions().singleOrNull { it.answers(qualifier) } ?: return emptyList()
    return names.typeNames().filter { name -> environment.catalogTypeNamed(name).count { it.extension == extension } == 1 }.map(::typeOffer)
}

/** Whether naming [type] with arguments builds a value of it. */
private fun Checker.isConstructible(type: TypeUse): Boolean {
    val representation = schema(type)?.representation ?: return false
    return representation.isInstantiable() && representation !is ResolvedRepresentation.LinkWrapper
}
