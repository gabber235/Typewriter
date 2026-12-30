package com.typewritermc.formula.check

import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Expression
import com.typewritermc.formula.syntax.Member
import com.typewritermc.formula.syntax.Name
import com.typewritermc.formula.syntax.writtenName
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.TypeUse

// Lookup order: lambda and block levels, the function's own context and parameters, then names the source stores
// references for, cases of the expected union, provider functions, and catalog types. A name none of those knows can still
// be a field of an output a chain brings along, and `engine` is then the one the formula runs on.

/** One value a scope level binds. A local function still being checked without a result type has a null [type]. */
internal data class Bound(
    val name: String,
    val type: TypeUse?,
    val meaning: NameMeaning,
    val isContext: Boolean = false,
    /** Where its value came from, which only what asks an engine about it needs. */
    val origins: Lazy<Origins> = lazyOf(Origins.UNKNOWN),
)

/** A level of names. Levels never change, so a `let` opens a new level and a later `let` of the same name shadows it. */
internal class Scope private constructor(
    private val parent: Scope?,
    private val bound: Map<String, Bound>,
    private val known: Map<ReadPart, TypeUse>,
) {
    fun with(vararg values: Bound): Scope = Scope(this, values.associateBy(Bound::name), emptyMap())

    fun with(values: List<Bound>): Scope = Scope(this, values.associateBy(Bound::name), emptyMap())

    /** A level where each of [parts] is known to be of a type, as behind the condition that found it out. */
    fun knowing(parts: Map<ReadPart, TypeUse>): Scope = if (parts.isEmpty()) this else Scope(this, emptyMap(), parts)

    /** Every name bound here, innermost first. */
    val names: Set<String> get() = generateSequence(this, Scope::parent).flatMapTo(linkedSetOf()) { it.bound.keys }

    /** The innermost binding of [name]. */
    fun find(name: String): Bound? = generateSequence(this, Scope::parent).firstNotNullOfOrNull { it.bound[name] }

    /** The type [part] is known to be of here, or null when nothing says more than what gives it. */
    fun known(part: ReadPart): TypeUse? {
        val names = part.names
        var level: Scope? = this
        while (level != null) {
            level.known[part]?.let { return it }
            if (names.any(level.bound::containsKey)) return null
            level = level.parent
        }
        return null
    }

    /** Each level's bindings whose type [accepts], innermost level first, skipping levels with none. */
    fun levelsMatching(accepts: (TypeUse) -> Boolean): List<List<Bound>> {
        val levels = mutableListOf<List<Bound>>()
        val hidden = mutableSetOf<String>()
        var level: Scope? = this
        while (level != null) {
            val matching = level.bound.values.filter { it.name !in hidden && it.type != null && accepts(it.type) }
            if (matching.isNotEmpty()) levels += matching
            hidden += level.bound.keys
            level = level.parent
        }
        return levels
    }

    companion object {
        fun root(
            context: List<FunctionParameterUse>,
            parameters: List<FunctionParameterUse>,
            known: Map<ReadPart, TypeUse>,
        ): Scope {
            val contextLevel =
                context.map {
                    Bound(it.name, it.type, NameMeaning.Parameter, isContext = true, origins = lazyOf(Origins.ofContext(it.name, it.type)))
                }
            val parameterLevel = parameters.map { Bound(it.name, it.type, NameMeaning.Parameter) }
            return Scope(null, contextLevel.associateBy(Bound::name), known).with(parameterLevel)
        }
    }
}

/** What a name in an expression position turned out to be. */
internal sealed interface Named {
    /** A value: a local, a parameter or a resource, with the node that reads it. */
    data class Value(
        val node: CheckedExpression,
    ) : Named

    data class Case(
        val type: TypeUse,
    ) : Named

    data class Functions(
        val functions: List<FormulaFunction>,
    ) : Named

    /** A type: a catalog type, or a `Definition<Type>` resource holding one. */
    data class Type(
        val type: TypeUse,
    ) : Named

    /** Nothing to check further: an unknown name, an emptied reference, or a type that is no plain type. */
    data object Nothing : Named
}

/** Looks [name] up for an expression position. [expected] offers its union's cases. */
internal fun Checker.lookup(
    name: Name,
    expected: TypeUse?,
    scope: Scope,
): Named =
    when (val named = meaning(name, expected, scope)) {
        is Named.Value -> Named.Value(asKnown(named.node, scope))
        else -> named
    }

private fun Checker.meaning(
    name: Name,
    expected: TypeUse?,
    scope: Scope,
): Named {
    caret?.reach(name, expected) { CaretPlace.Value(scope) }
    if (name.book == null) scope.find(name.text)?.let { bound -> return local(name, bound) }
    referenceAt[name.span]?.let { stored ->
        val target = stored.target ?: return emptied(name, stored.output)
        val output = stored.output ?: return resource(name, target, scope)
        return storedOutput(name, OutputName(target, output))
    }
    val candidates = candidates(name)
    if (name.book != null) return undeclared(name, candidates, emptyList())
    eventField(name, scope)?.let { field ->
        answer(name, NameMeaning.Parameter, emptyList())
        return Named.Value(field)
    }
    caseNamed(name.text, expected)?.let { case ->
        answer(name, NameMeaning.Case, candidates)
        return Named.Case(case)
    }
    return shared(name, candidates)
}

/** What [name] means everywhere in a realm: a function, else a type. When it is neither, it can still be what an entry gives. */
private fun Checker.shared(
    name: Name,
    candidates: List<ResourceId>,
): Named {
    val outputs = outputsNamed(name.text)
    val functions = environment.functions(name.text)
    if (functions.isNotEmpty()) {
        answer(name, NameMeaning.Provider, candidates, outputs)
        return Named.Functions(functions)
    }
    builtinType(name.text)?.let { type ->
        answer(name, NameMeaning.CatalogType, candidates, outputs)
        return Named.Type(type)
    }
    val type = catalogType(emptyList(), name.text, name.span)
    if (type != null) {
        answer(name, NameMeaning.CatalogType, candidates, outputs)
        return if (type == ERROR) Named.Nothing else Named.Type(type)
    }
    return undeclared(name, candidates, outputs.ifEmpty { outputsNamed(name.text, fields = true) })
}

/** The resources [name] can bind to: those of the book it is written behind, else those in scope. */
internal fun Checker.candidates(name: Name): List<ResourceId> =
    name.book?.let { environment.inBook(it, name.text).orEmpty() } ?: environment.inScope(name.text)

/**
 * `party.coins` as the one name it is where `party` is an imported book, or null for a plain member read. Everything else
 * called `party` wins from a book, so an import never changes what a formula already says. A saved name says itself that it
 * is one, whatever its book goes by now.
 */
internal fun Checker.behindBook(
    expression: Expression,
    scope: Scope,
    expected: TypeUse? = null,
): Name? {
    val member = (expression as? Member)?.takeUnless { it.safe } ?: return null
    val book = member.target as? Name ?: return null
    val whole =
        behindBook(book, member.name, member.span) { scope.find(book.text) != null || isEventField(book.text, scope) } ?: return null
    caret?.reach(book) { CaretPlace.Value(scope) }
    caret?.reach(member.name, expected) { CaretPlace.InBook(book.text) }
    return whole
}

/** [behindBook] for a [book] and the [name] behind it that together stand at [span]. */
internal fun Checker.behindBook(
    book: Name,
    name: Name,
    span: TextSpan,
    isLocal: () -> Boolean,
): Name? {
    val whole = Name(name.text, span, book.text)
    if (span in referenceAt) return whole
    if (book.span in referenceAt || isLocal() || isNamed(book.text)) return null
    if (environment.extensions().any { it.answers(listOf(book.text)) }) return null
    if (environment.inBook(book.text, name.text) != null) return whole
    bookless[book.span] = name.text
    return null
}

/** [expression] as a name, also one behind its book, or null when it is anything else. */
internal fun Checker.asName(
    expression: Expression,
    scope: Scope,
): Name? = expression as? Name ?: behindBook(expression, scope)

/** [name] where nothing is called so. It can still be `engine`, which any real name wins from, also an ambiguous one. */
private fun Checker.undeclared(
    name: Name,
    candidates: List<ResourceId>,
    offered: List<OutputName>,
): Named {
    if (name.book == null && candidates.isEmpty() && offered.isEmpty()) {
        engineNamed(name)?.let { engine ->
            answer(name, NameMeaning.Parameter, emptyList())
            return Named.Value(engine)
        }
    }
    answer(name, NameMeaning.Unknown, candidates, offered)
    unknown(name, candidates, offered)
    return Named.Nothing
}

private fun Checker.local(
    name: Name,
    bound: Bound,
): Named {
    answer(name, bound.meaning, emptyList())
    if (bound.isContext) trace.context += bound.name
    val type = bound.type
    if (type == null) {
        report(
            name.span,
            "formula_recursive_needs_result",
            "`${name.text}` calls itself, so it needs its result type, as in `let ${name.text}(...): Int = ...`",
        )
        return Named.Nothing
    }
    return Named.Value(LocalRead(bound.name, type, name.span))
}

private fun Checker.resource(
    name: Name,
    target: ResourceId,
    scope: Scope,
): Named {
    answer(name, NameMeaning.Resource(target), emptyList())
    // A target that gives no type has its own finding, as a missing type does.
    val value = environment.reference(target) ?: return Named.Nothing
    if (needsUse(target, name) || isWholeBook(value, name)) return Named.Nothing
    if (value.madeBy != null) {
        madeUnnamed(name)
        return Named.Nothing
    }
    val keys = keysHere(value, name, scope)
    val naming = normalize(value.type)
    if (naming == TYPE_VALUE) {
        val held = environment.typeValue(target)?.let(::normalize)
        if (held == null) {
            report(name.span, "formula_type_not_plain", "`${name.text}` holds a formula, not a plain type, so it cannot be used as a type")
            return Named.Nothing
        }
        return Named.Type(held)
    }
    return Named.Value(ResourceRead(target, naming, name.span, keys))
}

/**
 * A name whose stored reference a delete emptied: silent, since the reference has its own finding, and offering the
 * resources scope has for its text, so a commit that makes one can bind it again. What another entry gives is never
 * offered, since it comes from elsewhere however it is called; neither is anything for the [output] of a deleted entry.
 */
internal fun Checker.emptied(
    name: Name,
    output: String? = null,
): Named {
    answer(name, NameMeaning.Deleted(name.text, output), if (output == null) candidates(name) else emptyList())
    return Named.Nothing
}

/** Reports that [name] means nothing or several things. After a dot it takes [keys], which have to follow it once its book stands before it. */
internal fun Checker.unknown(
    name: Name,
    candidates: List<ResourceId>,
    outputs: List<OutputName> = emptyList(),
    keys: List<TextSpan> = emptyList(),
) {
    if (outputs.isNotEmpty() && candidates.size + outputs.size > 1) {
        val message = "Several things are named `${name.text}` here; write the entry it comes from first, as in `entry.${name.text}`"
        report(name.span, "formula_ambiguous_name", message)
    } else if (candidates.size > 1) {
        report(name.span, "formula_ambiguous_name", "Several things are named `${name.text}` here; ${sayingWhich(name, candidates, keys)}")
    } else if (name.book != null) {
        report(name.span, "formula_unknown_name", "The book `${name.book}` has nothing named `${name.text}`")
    } else {
        report(name.span, "formula_unknown_name", "`${name.text}` is unknown")
    }
}

/** How to write which of [candidates] the ambiguous [name] means, where writing its book in front of it tells them apart. */
private fun Checker.sayingWhich(
    name: Name,
    candidates: List<ResourceId>,
    keys: List<TextSpan>,
): String {
    val given = if (keys.isEmpty()) "" else keys.joinToString(prefix = "(", postfix = ")") { written(it) }
    val books = if (name.book == null) candidates.map(environment::bookOf) else emptyList()
    val forms =
        books
            .filterNotNull()
            .distinct()
            .sorted()
            .map { quoted("${writtenName(it)}.${writtenName(name.text)}$given") }
    return if (forms.size == candidates.size) "write ${forms.joinToString(" or ")}" else "rename one of them"
}

/** [code] as a message shows it. Code that itself has backticks stands between double ones. */
private fun quoted(code: String): String = if ('`' in code) "`` $code ``" else "`$code`"

internal fun Checker.answer(
    name: Name,
    meaning: NameMeaning,
    candidates: List<ResourceId>,
    outputs: List<OutputName> = emptyList(),
    key: String? = null,
) {
    val member = bookless[name.span].takeIf { meaning == NameMeaning.Unknown && key == null }
    trace.names += NameAnswer(name.span, name.text, meaning, candidates, outputs, key, name.book, member)
}
