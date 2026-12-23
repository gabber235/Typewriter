package com.typewritermc.live.codegen

import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.google.devtools.ksp.symbol.KSFunctionDeclaration
import com.google.devtools.ksp.symbol.KSNode
import com.google.devtools.ksp.symbol.KSType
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
        rule.returnType?.resolve()?.liveClass() ?: return LiveRuleRejection("A rule on a live value returns a live value.", rule)
    val keys = result.liveKeys().map { it.name?.asString().orEmpty() to it.type.resolve() }
    val inputs =
        listOf(Input(null, checkNotNull(rule.extensionReceiver).resolve(), rule)) +
            (rule.contextParameters.map { Triple(it.name, it.type, it) } + rule.parameters.map { Triple(it.name, it.type, it) })
                .map { (name, type, node) -> Input(name?.asString(), type.resolve(), node) }
    val identities = inputs.filter { it.type.isIdentity() }.map { it.name.orEmpty() to it.type }
    val told = mutableSetOf<String>()
    for (input in inputs) {
        val live = input.type.liveClass()
        val asked =
            when {
                live != null -> live.liveKeys().map { it.name?.asString().orEmpty() to it.type.resolve() }
                input.type.isIdentity() -> listOf(input.name.orEmpty() to input.type)
                else -> return LiveRuleRejection("A live rule takes only identities and live values.", input.node)
            }
        for (key in asked) {
            told +=
                keys.keyFor(key, beside = if (live != null) asked else identities) ?: return missing(result, live, key.first, input.node)
        }
    }
    val untold = keys.firstOrNull { it.first !in told } ?: return null
    return LiveRuleRejection(
        "A live rule must be told every key: ${result.simpleName.asString()}.${untold.first} is not in its parameters.",
        rule,
    )
}

private class Input(
    val name: String?,
    val type: KSType,
    val node: KSNode,
)

private fun missing(
    result: KSClassDeclaration,
    live: KSClassDeclaration?,
    key: String,
    at: KSNode,
): LiveRuleRejection {
    val name = listOfNotNull(live?.simpleName?.asString(), key).joinToString(".")
    return LiveRuleRejection(
        "A live rule reads values of the keys its result has, and ${result.simpleName.asString()} does not have $name.",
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

private fun KSType.liveClass(): KSClassDeclaration? = (declaration as? KSClassDeclaration)?.takeIf { it.implements(TypewriterApi.Live) }

internal fun KSType.isIdentity(): Boolean =
    !isMarkedNullable && (
        declaration.qualifiedName?.asString() == TypewriterApi.Identity.canonicalName ||
            (declaration as? KSClassDeclaration)?.implements(TypewriterApi.Identity) == true
    )
