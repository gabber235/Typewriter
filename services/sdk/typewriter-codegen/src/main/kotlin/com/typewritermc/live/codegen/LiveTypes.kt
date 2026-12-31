package com.typewritermc.live.codegen

import com.google.devtools.ksp.getDeclaredProperties
import com.google.devtools.ksp.symbol.KSClassDeclaration
import com.google.devtools.ksp.symbol.KSFunctionDeclaration
import com.google.devtools.ksp.symbol.KSType
import com.google.devtools.ksp.symbol.KSTypeAlias
import com.google.devtools.ksp.symbol.KSValueParameter
import com.google.devtools.ksp.symbol.Variance
import com.typewritermc.codegen.TypewriterApi
import com.typewritermc.codegen.argument
import com.typewritermc.codegen.implements
import com.typewritermc.codegen.rawAnnotation
import com.typewritermc.types.TypewriterType
import kotlin.uuid.Uuid

/**
 * A live type as a rule names it: `Health`, or `Mirror<Protagonist, Position>` with what it stands for in place of each
 * type parameter. Every combination of type arguments is a live type of its own.
 */
internal class LiveType(
    val declaration: KSClassDeclaration,
    val type: KSType,
) {
    val generic: Boolean = declaration.typeParameters.isNotEmpty()
    val name: String = declaration.simpleName.asString()
    val watched: Boolean = declaration.isA(TypewriterApi.Watched)
    val shown: Boolean = declaration.isA(TypewriterApi.Shown) || declaration.isA(TypewriterApi.ShownHere)

    /** What an engine names this type by: the id it declares, or for a generic one also those of its type arguments. Null when open. */
    val id: String? = if (generic) type.identityText() else declaration.typeId()

    /** The name of what is generated for it, such as `MirrorProtagonistPosition`. */
    val baseName: String = type.joinedName()

    val keys: List<LiveField> = declaration.liveKeys().map(::field)
    val fields: List<LiveField> =
        declaration.primaryConstructor
            ?.parameters
            .orEmpty()
            .minus(declaration.liveKeys().toSet())
            .map(::field)

    /** What a formula calls [key]: by the name of its type in a mirror, whose key says nothing about itself. */
    fun formulaName(key: LiveField): String = if (declaration.isA(TypewriterApi.Mirror)) key.type.spokenName() else key.name

    /** What formulas read it by: a mirror by the name of its value, any other by its own. */
    val readerName: String get() = (mirrored?.simpleName?.asString() ?: name).replaceFirstChar { it.lowercase() }

    private val mirrored: KSClassDeclaration? =
        if (declaration.isA(TypewriterApi.Mirror)) {
            fields
                .single()
                .type
                .expanded()
                .declaration as? KSClassDeclaration
        } else {
            null
        }

    /** Why no rule can give a value of this type, or null when one can. */
    val refusal: String?
        get() =
            when {
                watched -> {
                    "The engine works out what a watched formula gives, so no rule returns it."
                }

                shown -> {
                    "The engine works out what overrides show, so no rule returns it."
                }

                id == null -> {
                    OPEN_LIVE_TYPE
                }

                mirrored != null && mirrored.typeId() == null -> {
                    "A mirror is read by the name of its value, and ${mirrored.simpleName.asString()} says nothing about itself. " +
                        "Give it a live record of its own."
                }

                else -> {
                    null
                }
            }

    private fun field(parameter: KSValueParameter): LiveField {
        val field = checkNotNull(parameter.name).asString()
        if (!generic) return LiveField(field, parameter.type.resolve())
        return LiveField(field, declaration.getDeclaredProperties().first { it.simpleName.asString() == field }.asMemberOf(type))
    }
}

/** One key or value of a [LiveType], with its type arguments filled in. */
internal class LiveField(
    val name: String,
    val type: KSType,
)

internal const val OPEN_LIVE_TYPE = "A live value names each of its type arguments."

/** The live type this is, or null for any other type. */
internal fun KSType.liveType(): LiveType? {
    val type = expanded()
    val declaration = type.declaration as? KSClassDeclaration ?: return null
    return if (declaration.implements(TypewriterApi.Live)) LiveType(declaration, type.makeNotNullable()) else null
}

/** The live type this rule gives, or null when it gives something else. */
internal fun KSFunctionDeclaration.returnedLive(): LiveType? = returnType?.resolve()?.liveType()

/**
 * Why this rule cannot give the live value it returns, or null when it can or returns none. The alias of a generic live
 * type is what declares it to formulas, so a rule that returns one without an alias would write what no formula can read.
 */
internal fun KSFunctionDeclaration.liveRefusal(): String? {
    val given = returnedLive() ?: return null
    val alias = returnType?.resolve()?.declaration as? KSTypeAlias
    val declared = !given.generic || alias?.typeParameters?.isEmpty() == true
    return given.refusal ?: if (declared) null else given.undeclared()
}

private fun LiveType.undeclared(): String {
    val alias =
        type.arguments.joinToString("") {
            it.type
                ?.resolve()
                ?.joinedName()
                .orEmpty()
        }
    return "Formulas know a $name by its alias. Declare `typealias $alias = ${type.written()}` in the common source part " +
        "and return $alias."
}

/** This type as an author writes it, without packages. */
private fun KSType.written(): String {
    val type = expanded()
    val arguments = type.arguments.map { it.type?.resolve()?.written() ?: "*" }
    return type.declaration.simpleName.asString() +
        (if (arguments.isEmpty()) "" else arguments.joinToString(", ", "<", ">")) +
        (if (type.isMarkedNullable) "?" else "")
}

/** What a type alias stands for, or this type when it is none. */
internal fun KSType.expanded(): KSType {
    val alias = declaration as? KSTypeAlias ?: return this
    val meant = alias.type.resolve().expanded()
    return if (isMarkedNullable) meant.makeNullable() else meant
}

/** The keys of a live record in declared order. */
internal fun KSClassDeclaration.liveKeys(): List<KSValueParameter> =
    primaryConstructor?.parameters.orEmpty().filter { parameter ->
        parameter.annotations.any { annotation ->
            (annotation.annotationType.resolve().declaration as? KSClassDeclaration)?.isA(TypewriterApi.Key) == true
        }
    }

/** The declared id of a catalog type in its canonical form, or null when it declares none or no UUID. */
internal fun KSClassDeclaration.typeId(): String? =
    (rawAnnotation(TypewriterType::class)?.argument("id") as? String)
        ?.let(Uuid::parseOrNull)
        ?.toHexString()

internal fun KSClassDeclaration.isA(type: com.squareup.kotlinpoet.ClassName): Boolean = qualifiedName?.asString() == type.canonicalName

private fun KSType.identityText(): String? {
    val type = expanded()
    val declaration = type.declaration as? KSClassDeclaration ?: return null
    val own = declaration.typeId() ?: declaration.qualifiedName?.asString() ?: return null
    val arguments =
        type.arguments.map { argument ->
            if (argument.variance == Variance.STAR) return null
            argument.type?.resolve()?.identityText() ?: return null
        }
    return own + (if (arguments.isEmpty()) "" else arguments.joinToString(",", "<", ">")) + (if (type.isMarkedNullable) "?" else "")
}

private fun KSType.joinedName(): String {
    val type = expanded()
    val arguments =
        type.arguments.joinToString("") { argument ->
            argument.type
                ?.resolve()
                ?.joinedName()
                .orEmpty()
        }
    return type.declaration.simpleName.asString() + arguments + (if (type.isMarkedNullable) "OrNull" else "")
}
