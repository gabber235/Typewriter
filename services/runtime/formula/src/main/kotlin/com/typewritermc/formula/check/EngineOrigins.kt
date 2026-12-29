package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Name
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.TypeUse

// Which server a value came from. An event can be observed on another server than the one the formula runs on, and what
// an entry gave a chain can be too, so asking a server what it reported about such a value asks the one it came from. The
// checker follows a value to the context slot it was read through, and reads the engine of that slot through a slot of its
// own. Where it cannot tell, or where two servers fit, the creator says which.

private const val ENGINE_SLOT = "engine:"
private const val LOCAL_SLOT = "${ENGINE_SLOT}local"
private const val ORIGIN_SLOT = "${ENGINE_SLOT}of:"

/** What a creator writes for the server a formula runs on, and after a value for the one it came from. */
internal const val ENGINE_NAME = "engine"
internal const val EVENT_SLOT = "event"

/** What a formula calls the player it runs for. */
const val PROTAGONIST_SLOT = "protagonist"

internal val ENGINE: TypeUse = EngineDefinition.id.use()

/** An engine a formula reads through a context slot no position declares. No parameter has such a name, since it holds a colon. */
sealed interface EngineSlot {
    val slot: String

    /** The engine the formula runs on. */
    data object Local : EngineSlot {
        override val slot get() = LOCAL_SLOT
    }

    /** The engine that what the context slot [origin] holds came from. */
    data class Of(
        val origin: String,
    ) : EngineSlot {
        override val slot get() = "$ORIGIN_SLOT$origin"
    }

    companion object {
        /** The engine the context slot [slot] holds, or null when it holds something else. */
        fun of(slot: String): EngineSlot? =
            when {
                slot == LOCAL_SLOT -> Local
                slot.startsWith(ORIGIN_SLOT) -> Of(slot.removePrefix(ORIGIN_SLOT))
                else -> null
            }
    }
}

/** The context slots a value was made from. With [isKnown] false, something else it was made from may come from any engine. */
internal data class Origins(
    val slots: Set<String>,
    val isKnown: Boolean = true,
) {
    /** The one slot this value came through, or null when there are none or several, or it cannot be told. */
    val single: String? get() = slots.singleOrNull()?.takeIf { isKnown }

    operator fun plus(other: Origins) = Origins(slots + other.slots, isKnown && other.isKnown)

    companion object {
        /** A value that is the same on every engine, such as one written out. */
        val NONE = Origins(emptySet())
        val UNKNOWN = Origins(emptySet(), isKnown = false)

        /** Where what the declared context slot [name] of [type] holds came from. */
        fun ofContext(
            name: String,
            type: TypeUse,
        ): Origins =
            when {
                name == EVENT_SLOT -> Origins(setOf(name))
                name == PROTAGONIST_SLOT || type == ENGINE -> NONE
                else -> UNKNOWN
            }
    }
}

/** Where the value of [node], which was checked in [scope], came from. Asked for only once something needs an engine. */
internal fun Checker.originsOf(
    node: CheckedExpression,
    scope: Scope,
): Lazy<Origins> = lazy(LazyThreadSafetyMode.NONE) { originsOf(node, scope, emptyMap()) }

private fun Checker.originsOf(
    node: CheckedExpression,
    scope: Scope,
    locals: Map<String, Origins>,
): Origins =
    when (node) {
        is LocalRead -> localOrigins(node.name, scope, locals)
        is FieldRead -> fieldOrigins(node, originsOf(node.target, scope, locals))
        is ResourceRead -> if (environment.reference(node.id)?.stored == true) Origins.UNKNOWN else Origins.NONE
        is If -> ifOrigins(node, scope, locals)
        is When -> whenOrigins(node, scope, locals)
        is Block -> blockOrigins(node, scope, locals)
        else -> madeOrigins(node) { originsOf(it, scope, locals) }
    }

private fun Checker.fieldOrigins(
    node: FieldRead,
    target: Origins,
): Origins = if (target == Origins.NONE || !isReference(node.target.type)) target else Origins.UNKNOWN

/** What [node] makes of its parts came from where those did, each as [of] tells, unless it only answers a question. */
private fun madeOrigins(
    node: CheckedExpression,
    of: (CheckedExpression) -> Origins,
): Origins =
    when (node) {
        is FunctionCall -> if (node.function.live != null) Origins.UNKNOWN else node.parts.map(of).union()
        is Construct, is ListOf, is MapOf, is SafeCast, is Elvis -> node.parts.map(of).union()
        is Constant, is KeyLiteral, is Equals, is Compare, is Logic, is Not, is TypeTest -> Origins.NONE
        else -> Origins.UNKNOWN
    }

private fun Checker.ifOrigins(
    node: If,
    scope: Scope,
    locals: Map<String, Origins>,
): Origins {
    val condition = originsOf(node.condition, scope, locals)
    return originsOf(node.otherwise, scope, locals) + originsOf(node.then, scope, locals + node.binding.names(condition))
}

private fun localOrigins(
    name: String,
    scope: Scope,
    locals: Map<String, Origins>,
): Origins =
    when {
        OutputName.of(name) != null -> Origins(setOf(name))
        EngineSlot.of(name) != null -> Origins.NONE
        else -> locals[name] ?: scope.originsOfName(name)
    }

private fun Scope.originsOfName(name: String): Origins = find(name)?.origins?.value ?: Origins.UNKNOWN

private fun Checker.whenOrigins(
    node: When,
    scope: Scope,
    locals: Map<String, Origins>,
): Origins {
    val subject = node.subject?.let { originsOf(it, scope, locals) } ?: Origins.NONE
    val named = locals + listOfNotNull(node.subjectName?.let { it to subject })
    return node.arms
        .map { arm ->
            val bound = arm.patterns.filterIsInstance<CheckedPattern.Is>().flatMap { it.bindings }
            originsOf(arm.body, scope, bound.fold(named) { all, (_, binding) -> all + binding.names(subject) })
        }.union()
}

private fun Checker.blockOrigins(
    node: Block,
    scope: Scope,
    locals: Map<String, Origins>,
): Origins {
    var inner = locals
    var early = Origins.NONE
    for (line in node.lines) {
        when (line) {
            is LetLine -> {
                line.otherwise?.let { early += originsOf(it, scope, inner) }
                inner = inner + line.binding.names(originsOf(line.value, scope, inner))
            }

            is FunctionLine -> {
                inner = inner + (line.name to Origins.UNKNOWN)
            }

            is ExpressionLine -> {
                Unit
            }
        }
    }
    return early + originsOf(node.result, scope, inner)
}

/** Every name this binds, each holding something that came from [origins]. */
private fun CheckedBinding?.names(origins: Origins): Map<String, Origins> =
    when (this) {
        is CheckedBinding.Named -> mapOf(name to origins)
        is CheckedBinding.Fields -> fields.fold(emptyMap<String, Origins>()) { all, (_, binding) -> all + binding.names(origins) }
        CheckedBinding.Ignored, null -> emptyMap()
    }

private fun List<Origins>.union(): Origins = fold(Origins.NONE, Origins::plus)

/** Whether a field of a value of [type] is read from the resource it points at, which content says and no engine. */
private fun Checker.isReference(type: TypeUse): Boolean = type.nonNull().let { recordBehind(it) != it || definitionBehind(it) != null }

/**
 * The engine a call asks through its open [slot]: the one everything it was [given] came from, else the one scope holds,
 * else the one it runs on when no other can be meant. Anything else is for the creator to choose.
 */
internal fun Checker.engineFor(
    slot: FunctionParameterTemplate,
    given: List<CheckedExpression>,
    span: TextSpan,
    scope: Scope,
): CheckedExpression? {
    val origins = given.map { originsOf(it, scope).value }.union()
    origins.single?.let { return engineOf(it, span) }
    scope.levelsMatching { it == ENGINE }.firstOrNull()?.singleOrNull()?.let { chosen ->
        if (chosen.isContext) trace.context += chosen.name
        return LocalRead(chosen.name, ENGINE, span)
    }
    if (origins == Origins.NONE && hasEngine && !declares(EVENT_SLOT) && outputs.isEmpty()) return localEngine(span)
    if (hasEngine) {
        val here = "this server with `${slot.name} = engine`"
        val event = "the one of the event with `${slot.name} = event.engine`".takeIf { declares(EVENT_SLOT) }
        val ways = listOfNotNull(here, event).joinToString(" or ")
        report(span, "formula_engine_ambiguous", "This can be asked of several servers; choose $ways")
    } else {
        val missing = "This asks a server what it has, and nothing here says which; pass one as `${slot.name}`"
        report(span, "formula_engine_unavailable", missing)
    }
    return null
}

/** Whether this formula runs on an engine it can name. One a schedule or a stored value runs, or that is pure, has none. */
internal val Checker.hasEngine: Boolean get() = declares(EVENT_SLOT) || declares(PROTAGONIST_SLOT) || declares(ENGINE_NAME, ENGINE)

/**
 * Whether this slot is the engine the formula runs on. It is read as `engine` where nothing else has that name, and never
 * fills in for an engine that has to be chosen.
 */
internal val FunctionParameterUse.isEngine: Boolean get() = name == ENGINE_NAME && type == ENGINE

/** `engine` where nothing else has that name: the engine this formula runs on, or null when it runs on none. */
internal fun Checker.engineNamed(name: Name): CheckedExpression? =
    if (name.text == ENGINE_NAME && hasEngine) localEngine(name.span) else null

/** `value.engine` for a value read whole from one slot: the engine it came from, which is null when the value is. */
internal fun Checker.engineMember(
    target: CheckedExpression,
    name: Name,
    scope: Scope,
    span: TextSpan,
): CheckedExpression? {
    if (name.text != ENGINE_NAME || target !is LocalRead) return null
    val origin = originsOf(target, scope).value.single ?: return null
    val engine = engineOf(origin, span)
    return if (target.type.isNullable) engine.copy(type = ENGINE.orNull()) else engine
}

private fun Checker.localEngine(span: TextSpan): LocalRead = engineRead(FunctionParameterUse(name = LOCAL_SLOT, type = ENGINE), span)

/** Reads the engine of the slot [origin]. It is there whenever what the slot holds is, so what asks it needs no null check. */
private fun Checker.engineOf(
    origin: String,
    span: TextSpan,
): LocalRead {
    val mayBeAbsent = outputs.any { it.slot.name == origin && it.type.isNullable }
    return engineRead(FunctionParameterUse(name = EngineSlot.Of(origin).slot, type = if (mayBeAbsent) ENGINE.orNull() else ENGINE), span)
}

private fun Checker.engineRead(
    slot: FunctionParameterUse,
    span: TextSpan,
): LocalRead {
    trace.engines += slot
    trace.context += slot.name
    return LocalRead(slot.name, ENGINE, span)
}
