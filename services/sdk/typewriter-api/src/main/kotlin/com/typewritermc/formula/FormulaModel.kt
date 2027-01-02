package com.typewritermc.formula

import com.typewritermc.configuration.default
import com.typewritermc.discovery.Authoring
import com.typewritermc.types.DeletionPolicy
import com.typewritermc.types.FORMULA_TYPE_ID
import com.typewritermc.types.Many
import com.typewritermc.types.Naming
import com.typewritermc.types.Ref
import com.typewritermc.types.ReferenceContract
import com.typewritermc.types.RelationDeletePolicy
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterKotlinOnly
import com.typewritermc.types.TypewriterType
import com.typewritermc.types.VAR_TYPE_ID
import com.typewritermc.types.use
import kotlinx.serialization.Serializable
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse

/** A range of a formula's source text, in UTF-16 code units, end exclusive. */
@Serializable
@TypewriterType(id = TEXT_SPAN_TYPE_ID)
data class TextSpan(
    val start: Int,
    val end: Int,
)

/**
 * Links content to the resources it names. Creator references inside content types and the targets of formula
 * references are both links of this one contract. Deleting a target clears the link.
 */
@ReferenceContract(CONTENT_REFERENCES_RELATION_ID)
interface ContentReferencesContract : Naming {
    interface Source : Many<Resource>

    @DeletionPolicy(RelationDeletePolicy.CLEAR)
    interface Target : Many<Resource>
}

/**
 * A name in a formula's source at [at] that resolved to [target]. A rename of the target rewrites nothing. With an
 * [output] the name does not mean the target itself but what it gives the chain under that name: the text is the name of
 * the output or of a field of it, and it stays as written whatever the target is called. With a [key] no text says it: the
 * variable named at the same place takes that key from the [output], as `coins` takes its `protagonist`.
 */
@Serializable
@TypewriterType(id = FORMULA_REFERENCE_TYPE_ID)
data class FormulaReference(
    val at: TextSpan,
    val target: Ref<ContentReferences.Source, Resource>,
    val output: String? = null,
    val key: String? = null,
)

/**
 * The stored body of a function: its source text and the resources the source names. Every function type stores its
 * values as this record.
 */
@Serializable
@TypewriterType(id = FORMULA_TYPE_ID)
data class Formula(
    val source: String,
    val references: List<FormulaReference> = emptyList(),
)

object FormulaAuthoring : Authoring {
    /** The Realm finds what a formula names, so nobody has to fill that in. */
    val rules = FormulaDefinition.rules { references { default(emptyList()) } }
}

/**
 * A value an author either writes plainly or computes with a formula. In the catalog `Var<T, C>` is a closed record
 * whose second argument is the function type `(context of C) -> T`, so picking the plain or the formula form is
 * picking a case. [C] is only a marker in Kotlin: an interface whose properties are what the formula may read.
 */
@Serializable
@TypewriterType(id = VAR_TYPE_ID)
sealed interface Var<T, C> {
    /** The value as written. A function typed value stores its body here, as a [Formula]. */
    @Serializable
    data class Value<T, C>(
        val value: T,
    ) : Var<T, C>

    /** The value computed by [formula], which reads the context [C] names. */
    @Serializable
    data class Computed<T, C>(
        val formula: Formula,
    ) : Var<T, C>

    /**
     * A value written plainly except for some parts, which formulas give. It has no whole [T] until a run evaluates it,
     * since a formula has no place in, say, a number's slot, so it only keeps what is stored. The catalog knows it as a
     * [Value]. Read it through a scope for its value, or by its path for one plain part.
     */
    @TypewriterKotlinOnly
    class Mixed<T, C> internal constructor(
        internal val authored: DataValue,
    ) : Var<T, C> {
        override fun equals(other: Any?): Boolean = other is Mixed<*, *> && authored == other.authored

        override fun hashCode(): Int = authored.hashCode()

        override fun toString(): String = "Mixed(authored=$authored)"
    }
}

/** The context of a Definition's formulas: it names nothing, so they are pure by construction. */
interface DefinitionScope

/** The type of a `Var<T, DefinitionScope>` whose T is [type]. */
fun definitionVar(type: TypeUse): TypeUse =
    VarDefinition.id.use(listOf(type, TypeUse.createFunction(context = emptyList(), parameters = emptyList(), result = type)))

const val TEXT_SPAN_TYPE_ID = "a869bc7c438547b3a3e8969864bfbe64"
const val FORMULA_REFERENCE_TYPE_ID = "71cb6e564abe4e89ba39d207bd227744"
const val CONTENT_REFERENCES_RELATION_ID = "4e4373d69e5a4445870fd0f8f472b2b0"
