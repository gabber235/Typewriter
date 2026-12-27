package com.typewritermc.discovery

import skirout.editor.v1.type_catalog.TypeDefinitionId
import kotlin.reflect.KClass

/**
 * A family of values formulas write out by name, such as `minecraft.block`: what follows it is one value of [type], so
 * `minecraft.block.diamond_ore` is a block type. Reading one asks nothing of the world, so it is the same everywhere.
 */
class LiteralName(
    val domain: String,
    val name: String,
    val type: TypeDefinitionId,
    private val source: (String) -> Any,
) {
    /** The value [written] names, or what is wrong with that spelling, in words for a creator. */
    fun read(written: String): WrittenLiteral =
        runExtension<WrittenLiteral>({ WrittenLiteral.Value(source(written)) }) { failure ->
            WrittenLiteral.Refused(failure.message ?: "`$written` is no $name.")
        }
}

sealed interface WrittenLiteral {
    data class Value(
        val value: Any,
    ) : WrittenLiteral

    data class Refused(
        val message: String,
    ) : WrittenLiteral
}

/** Every family of values the loaded extensions let formulas write out. */
class LiteralNames(
    val all: List<LiteralName>,
) {
    private val byName = all.associateBy { it.domain to it.name }

    /** The names a written value can start with, such as `minecraft`. */
    val domains: Set<String> = all.mapTo(linkedSetOf()) { it.domain }

    fun find(
        domain: String,
        name: String,
    ): LiteralName? = byName[domain to name]

    companion object {
        val NONE = LiteralNames(emptyList())
    }
}

internal class LiteralRegistration(
    val domain: String,
    val name: String,
    val type: KClass<*>,
    val read: (String) -> Any,
)

/**
 * Joins the literals each provider registers. Load drops, and adds to the failures, a family of values of a type nobody
 * declares or another artifact does, and a second one under the same name.
 */
internal class LiteralCollection(
    private val declarations: List<OwnedTypeDeclaration>,
) {
    private val said = mutableListOf<Pair<OwnedDynamic, LiteralRegistration>>()

    fun add(
        owned: OwnedDynamic,
        registrations: List<LiteralRegistration>,
    ) {
        registrations.mapTo(said) { owned to it }
    }

    fun collect(failures: MutableList<DynamicRegistrationFailure>): LiteralNames {
        val names = linkedMapOf<Pair<String, String>, LiteralName>()
        said.forEach { (owned, literal) ->
            val written = "${literal.domain}.${literal.name}"
            val declared = declarations.firstOrNull { it.nativeClass == literal.type }
            val problem =
                when {
                    declared == null -> {
                        "literal_unknown_type" to "`$written` gives values of a type nobody declares."
                    }

                    declared.origin.artifact != owned.origin.artifact -> {
                        "literal_foreign_type" to "Only the artifact that declares a type may say how formulas write `$written`."
                    }

                    literal.domain to literal.name in names -> {
                        "duplicate_literal" to "Formulas already write another value as `$written`."
                    }

                    else -> {
                        names[literal.domain to literal.name] =
                            LiteralName(literal.domain, literal.name, declared.definition.id, literal.read)
                        null
                    }
                }
            if (problem != null) {
                failures += DynamicRegistrationFailure(owned, problem.first, IllegalArgumentException(problem.second))
            }
        }
        return if (names.isEmpty()) LiteralNames.NONE else LiteralNames(names.values.toList())
    }
}
