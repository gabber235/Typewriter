package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.VarDefinition
import com.typewritermc.formula.syntax.Member
import com.typewritermc.formula.syntax.Name
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.called
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.closedCases
import com.typewritermc.types.function
import com.typewritermc.types.isInstantiable
import com.typewritermc.types.isUnit
import com.typewritermc.types.listedCases
import com.typewritermc.types.named
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.AppliedSchema
import skirout.editor.v1.type_catalog.FunctionTypeUse
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.ResolvedField
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse

// Members on a type: a record's fields, read through any number of references, then the variables kept for such a value,
// then provider functions whose first context slot takes the type. A Var reads as its value wherever it sits in what a field holds.

/** How many references a field read follows before it gives up, so a reference loop cannot hang the checker. */
private const val MAX_REFERENCE_HOPS = 64

/** The resolved schema of [type], or null when the catalog cannot resolve it. */
internal fun Checker.schema(type: TypeUse): AppliedSchema? =
    schemas.getOrPut(type) { (environment.resolve(type) as? Resolution.Ready)?.value?.schema }

internal fun Checker.ancestors(type: TypeUse): List<NamedTypeUse> = schema(type)?.ancestors.orEmpty()

/** [type], or the error type when it names a content type that is gone. */
internal fun Checker.normalize(type: TypeUse): TypeUse = if (mentionsMissing(type)) ERROR else type

private fun Checker.mentionsMissing(type: TypeUse): Boolean =
    when (type) {
        is TypeUse.NamedWrapper -> {
            environment.isMissing(type.value.definition) || type.value.arguments.any { mentionsMissing(it) }
        }

        is TypeUse.NullableWrapper -> {
            mentionsMissing(type.value.value)
        }

        is TypeUse.FunctionWrapper -> {
            (type.value.context + type.value.parameters).any { mentionsMissing(it.type) } ||
                mentionsMissing(type.value.result)
        }

        else -> {
            false
        }
    }

/**
 * The record a value of [type] reads its fields from: the type itself, or what its references point at. A reference to
 * a definition or to every resource names no one record, so it reads from itself as an unreadable target does.
 */
internal fun Checker.recordBehind(type: TypeUse): TypeUse {
    var current = type
    repeat(MAX_REFERENCE_HOPS) {
        val link = schema(current)?.representation as? ResolvedRepresentation.LinkWrapper ?: return current
        val target = link.value.target as? ResourceMatch.TypeWrapper ?: return current
        current = normalize(target.value.use)
    }
    return current
}

/**
 * The type of field [name] on a value of [type], read through references; each `Var` in it reads as its value. A
 * reference to a definition reads the fields that need none of its arguments; a field that needs one is reported at
 * [at], since a formula has no type for an argument the reference leaves open.
 */
internal fun Checker.fieldType(
    type: TypeUse,
    name: String,
    at: TextSpan,
): TypeUse? {
    val record = recordBehind(type)
    if (record == ERROR) return ERROR
    if (environment.thingOf(record) != null || environment.bookOfUse(record) != null) return null
    definitionBehind(record)?.let { return openFieldType(it, name, at) }
    val field = schema(record)?.fields?.firstOrNull { it.key == name } ?: return null
    return normalize(readType(field.type))
}

/** The definition a reference of [type] names whatever its arguments, or null when [type] is no such reference. */
internal fun Checker.definitionBehind(type: TypeUse): TypeDefinitionId? {
    val link = schema(type)?.representation as? ResolvedRepresentation.LinkWrapper ?: return null
    return (link.value.target as? ResourceMatch.DefinitionWrapper)?.value
}

private fun Checker.openFieldType(
    definition: TypeDefinitionId,
    name: String,
    at: TextSpan,
): TypeUse? {
    val type = (environment.unappliedType(definition) as? Resolution.Ready)?.value ?: return null
    type.knownFields.firstOrNull { it.key == name }?.let { return normalize(readType(it.type)) }
    val waiting = (type as? ResourceType.Partial)?.schema?.dependentFields.orEmpty()
    if (waiting.none { it.owner.name == name }) return null
    report(at, "formula_open_member", "`$name` depends on a type argument this reference leaves open")
    return ERROR
}

/**
 * What a stored value of [type] reads as: every `Var` reads as its value wherever it sits, at the top, in a list, a set
 * or a map, or in another Var, so `List<Var<Int>>` reads as `List<Int>`. A record keeps its type; its Vars read as their
 * values when its fields are read.
 */
fun readType(type: TypeUse): TypeUse =
    when (type) {
        is TypeUse.NullableWrapper -> {
            readType(type.value.value).orNull()
        }

        is TypeUse.NamedWrapper -> {
            val named = type.value
            when {
                named.definition == VarDefinition.id && named.arguments.isNotEmpty() -> readType(named.arguments.first())
                named.definition in COLLECTIONS -> named.definition.use(named.arguments.map(::readType))
                else -> type
            }
        }

        else -> {
            type
        }
    }

/** What a creator writes after a live value that may not exist. */
private const val OR_NULL = "orNull"

private val COLLECTIONS = setOf(StandardTypes.list, StandardTypes.set, StandardTypes.map)

/** The case of [expected]'s closed record named [name]. */
internal fun Checker.caseNamed(
    name: String,
    expected: TypeUse?,
): TypeUse? {
    val owner = expected?.nonNull()?.takeUnless { it == ERROR } ?: return null
    val cases = schema(owner)?.representation?.listedCases() ?: return null
    val named = environment.catalogTypeNamed(name).map { it.type }
    return cases.firstOrNull { it.called == name || it.type.use in named }?.type?.use
}

/** The cases of a closed record, or null for any other type. */
internal fun Checker.closedCasesOf(type: TypeUse): List<TypeUse>? = schema(type)?.representation?.closedCases()?.map { it.use }

/**
 * `health.all` or `party.all`, or null when [member] is anything else. The name alone is a read of one value, for which scope may hold
 * nobody, so this comes before the target is read.
 */
internal fun Checker.everyValue(
    member: Member,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression? {
    everyRow(member, scope)?.let { return it }
    val target = member.target as? Name ?: return null
    if (member.name.text != ALL || environment.functions(target.text).none { it.live?.all != null }) return null
    val named = lookup(target, null, scope) as? Named.Functions ?: return null
    return callFunctions(
        named.functions.mapNotNull { it.live?.all },
        null,
        CallSite(emptyList(), expected, member.span, scope, name = target),
    )
}

/** Reports that [value], which may be null, is read as if it never is. */
internal fun Checker.readsNull(value: CheckedExpression) =
    report(value.span, "formula_nullable_read", "This may be null; use `?.`, `?:` or `if let`")

/** `target.name` as a value: a field, or a provider function called with the target as its first context slot. */
internal fun Checker.member(
    target: CheckedExpression,
    name: Name,
    safe: Boolean,
    expected: TypeUse?,
    scope: Scope,
    span: TextSpan,
): CheckedExpression {
    caret?.reach(name, expected) { CaretPlace.Member(target, safe, scope) }
    if (target.type == ERROR) return Invalid(ERROR, span)
    askedAs(target, name, span)?.let { return it }
    val reader = (target as? FunctionCall)?.function?.orNull
    if (reader != null && name.text == OR_NULL) return target.copy(function = reader, type = target.type.orNull(), span = span)
    if (target.type.isNullable && !safe) {
        readsNull(target)
        return Invalid(ERROR, span)
    }
    val site = CallSite(emptyList(), expected, span, scope, safe, name)
    boundKeyedRead(target, name, site)?.let { return it }
    thingRead(target, name, safe, span)?.let { return it }
    fieldMember(target, name, safe, CallSite(emptyList(), expected, span, scope, name = name))?.let { return it }
    engineMember(target, name, scope, span)?.let { return it }
    return providerMember(target, name, site)
}

/** The field of [target] called [name], or null when it has none. */
private fun Checker.fieldMember(
    target: CheckedExpression,
    name: Name,
    safe: Boolean,
    site: CallSite,
): CheckedExpression? {
    val field = fieldType(target.type.nonNull(), name.text, name.span) ?: return null
    val type = if (safe && target.type.isNullable) field.orNull() else field
    return readOrCall(FieldRead(target, name.text, safe, type, site.span), field.function, site)
}

/** [read] itself where a function is wanted or it is none, else what calling the [function] it gives with no arguments gives. */
private fun Checker.readOrCall(
    read: CheckedExpression,
    function: FunctionTypeUse?,
    site: CallSite,
): CheckedExpression = if (function == null || site.expected?.nonNull()?.function != null) read else invoke(read, function, site)

private fun Checker.providerMember(
    target: CheckedExpression,
    name: Name,
    site: CallSite,
): CheckedExpression {
    (target as? ResourceRead)?.let { entry -> outputMember(entry.id, name)?.let { return readOrCall(it, it.type.function, site) } }
    val functions = environment.functions(name.text)
    offeredKeyedRead(target, name, functions, site.span)?.let { return it }
    if (functions.isEmpty()) {
        report(name.span, "formula_unknown_member", "${shown(recordBehind(target.type.nonNull()))} has no member `${name.text}`")
        return Invalid(ERROR, site.span)
    }
    return callFunctions(functions, target, site)
}

/** A record of [type] built from [arguments]: by field name, or positionally in field order. */
internal fun Checker.construct(
    type: TypeUse,
    arguments: List<CallArgument>,
    span: TextSpan,
    scope: Scope,
): CheckedExpression {
    if (type == ERROR) {
        return Invalid(ERROR, span, arguments.filterIsInstance<CallArgument.Written>().map { infer(it.value, null, scope) })
    }
    val fields = constructorFields(type, span) ?: return Invalid(ERROR, span)
    val built = mutableMapOf<String, CheckedExpression>()
    var broken = false
    arguments.forEachIndexed { position, argument ->
        val field = fieldFor(argument, position, fields, type)
        if (field == null) {
            broken = true
            return@forEachIndexed
        }
        val wanted = normalize(readType(field.type))
        val value =
            when (argument) {
                is CallArgument.Written -> infer(argument.value, wanted, scope)
                is CallArgument.Given -> argument.node
            }
        expect(value, wanted)
        built[field.key] = value
    }
    for (field in fields.filterNot { it.key in built || it.fallback != null }) {
        report(span, "formula_missing_argument", "`${field.key}` is missing")
        broken = true
    }
    return if (broken) Invalid(ERROR, span, built.values.toList()) else Construct(built, type, span)
}

/** The fields a constructor of [type] takes, or null when no value of [type] can be built directly. */
private fun Checker.constructorFields(
    type: TypeUse,
    span: TextSpan,
): List<ResolvedField>? {
    val schema = schema(type)
    val representation = schema?.representation
    if (schema == null || representation == null || !representation.isInstantiable() ||
        representation is ResolvedRepresentation.LinkWrapper
    ) {
        report(span, "formula_not_constructible", "${shown(type)} cannot be built here; build one of its cases")
        return null
    }
    return if (representation.isUnit) emptyList() else schema.fields
}

/** The field [argument] gives: its named field, or the field at its position. */
private fun Checker.fieldFor(
    argument: CallArgument,
    position: Int,
    fields: List<ResolvedField>,
    type: TypeUse,
): ResolvedField? {
    val name = argument.name
    if (name == null) {
        return fields.getOrNull(position)
            ?: null.also { report(argument.span, "formula_too_many_arguments", "${shown(type)} has no more fields") }
    }
    return fields.firstOrNull { it.key == name.text }
        ?: null.also { report(name.span, "formula_unknown_parameter", "${shown(type)} has no field `${name.text}`") }
}
