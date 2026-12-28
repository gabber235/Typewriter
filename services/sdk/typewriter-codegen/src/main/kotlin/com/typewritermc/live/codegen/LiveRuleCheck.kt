package com.typewritermc.live.codegen

import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.google.devtools.ksp.symbol.KSFunctionDeclaration
import com.google.devtools.ksp.symbol.KSNode
import com.google.devtools.ksp.symbol.KSType
import com.google.devtools.ksp.symbol.KSTypeParameter
import com.google.devtools.ksp.symbol.Modifier
import com.typewritermc.codegen.TypewriterApi
import com.typewritermc.codegen.implements

/** Why a rule on a live value cannot work out another one, with where to say so. */
internal class LiveRuleRejection(
    val message: String,
    val at: KSNode,
)

/**
 * What is wrong with [rule], whose receiver is a live value, or null when an engine can run it. An engine works one value
 * out per key something reads, so every key of what the rule reads has to be a key of its result.
 */
internal fun liveRuleRejection(rule: KSFunctionDeclaration): LiveRuleRejection? {
    if (Modifier.SUSPEND in rule.modifiers) {
        return LiveRuleRejection("A live rule is worked out again whenever what it reads changes, so it cannot suspend.", rule)
    }
    val result =
        rule.returnedLive() ?: return LiveRuleRejection("A rule on a live value returns a live value.", rule)
    rule.liveRefusal()?.let { return LiveRuleRejection(it, rule) }
    val keys = result.keys.map { it.name to it.type }
    val inputs =
        listOf(Input(null, checkNotNull(rule.extensionReceiver).resolve(), rule)) +
            (rule.contextParameters.map { Triple(it.name, it.type, it) } + rule.parameters.map { Triple(it.name, it.type, it) })
                .map { (name, type, node) -> Input(name?.asString(), type.resolve(), node) }
    val identities = inputs.filter { it.type.isIdentity() }.map { it.name to it.type }
    inputs.forEach { input -> input.refusal?.let { return LiveRuleRejection(it, input.node) } }
    val told = mutableSetOf<String>()
    for (input in inputs) {
        val beside = if (input.live != null) input.asked else identities
        for (key in input.asked) {
            told += keys.keyFor(key, beside) ?: return missing(result, input.live, key.first, input.node)
        }
    }
    val untold = keys.firstOrNull { it.first !in told } ?: return null
    return LiveRuleRejection(
        "A live rule must be told every key: ${result.name}.${untold.first} is not in its parameters.",
        rule,
    )
}

private class Input(
    name: String?,
    val type: KSType,
    val node: KSNode,
) {
    val name: String = name.orEmpty()
    val live: LiveType? = type.liveType()

    /** The keys this is read by: those of a live value, or the identity itself. */
    val asked: List<Pair<String, KSType>> = live?.keys?.map { it.name to it.type } ?: listOf(this.name to type)

    /** Why no live rule takes this, or null when one can. */
    val refusal: String? =
        when {
            live != null -> OPEN_LIVE_TYPE.takeIf { live.generic && live.id == null }
            type.isIdentity() -> null
            else -> "A live rule takes only identities and live values."
        }
}

private fun missing(
    result: LiveType,
    live: LiveType?,
    key: String,
    at: KSNode,
): LiveRuleRejection {
    val name = listOfNotNull(live?.name, key).joinToString(".")
    return LiveRuleRejection(
        "A live rule reads values of the keys its result has, and ${result.name} does not have $name.",
        at,
    )
}

/** The key [asked] stands for: the one of its name, or the only one of its kind on both sides. The engine looks the same way. */
private fun List<Pair<String, KSType>>.keyFor(
    asked: Pair<String, KSType>,
    beside: List<Pair<String, KSType>>,
): String? {
    val alike = filter { it.second.required == asked.second.required }
    alike.firstOrNull { it.first == asked.first }?.let { return it.first }
    return alike.singleOrNull()?.first?.takeIf { beside.count { it.second.required == asked.second.required } == 1 }
}

private val KSType.required: KSType get() = makeNotNullable()

/** What a formula calls a value of this type that has no name of its own: `protagonist` for a Protagonist. */
internal fun KSType.spokenName(): String =
    expanded()
        .declaration.simpleName
        .asString()
        .replaceFirstChar { it.lowercase() }

internal fun KSType.isIdentity(): Boolean =
    !isMarkedNullable && (
        declaration.qualifiedName?.asString() == TypewriterApi.Identity.canonicalName ||
            (declaration as? KSClassDeclaration)?.implements(TypewriterApi.Identity) == true ||
            (declaration as? KSTypeParameter)?.bounds?.any { it.resolve().isIdentity() } == true
    )
