package com.typewritermc.formula.check

import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.syntax.Name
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
    scope.find(name.text)?.let { bound -> return local(name, bound) }
    referenceAt[name.span]?.let { stored ->
        val target = stored.target ?: return emptied(name, stored.output)
        val output = stored.output ?: return resource(name, target, scope)
        return storedOutput(name, OutputName(target, output))
    }
    eventField(name, scope)?.let { field ->
        answer(name, NameMeaning.Parameter, emptyList())
        return Named.Value(field)
    }
    val candidates = environment.inScope(name.text)
    caseNamed(name.text, expected)?.let { case ->
        answer(name, NameMeaning.Case, candidates)
        return Named.Case(case)
    }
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

/** [name] where nothing is called so. It can still be `engine`, which any real name wins from, also an ambiguous one. */
private fun Checker.undeclared(
    name: Name,
    candidates: List<ResourceId>,
    offered: List<OutputName>,
): Named {
    if (candidates.isEmpty() && offered.isEmpty()) {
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
    answer(name, NameMeaning.Deleted(name.text, output), if (output == null) environment.inScope(name.text) else emptyList())
    return Named.Nothing
}

internal fun Checker.unknown(
    name: Name,
    candidates: List<ResourceId>,
    outputs: List<OutputName> = emptyList(),
) {
    if (outputs.isNotEmpty() && candidates.size + outputs.size > 1) {
        val message = "Several things are named `${name.text}` here; write the entry it comes from first, as in `entry.${name.text}`"
        report(name.span, "formula_ambiguous_name", message)
    } else if (candidates.size > 1) {
        report(name.span, "formula_ambiguous_name", "Several things are named `${name.text}` here; qualify which one")
    } else {
        report(name.span, "formula_unknown_name", "`${name.text}` is unknown")
    }
}

internal fun Checker.answer(
    name: Name,
    meaning: NameMeaning,
    candidates: List<ResourceId>,
    outputs: List<OutputName> = emptyList(),
    key: String? = null,
) {
    trace.names += NameAnswer(name.span, name.text, meaning, candidates, outputs, key)
}
