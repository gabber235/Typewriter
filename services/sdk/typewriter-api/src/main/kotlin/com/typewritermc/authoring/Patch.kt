@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.authoring

import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse

/** Runtime evidence for a Kotlin type used as an argument to a generated definition. */
interface TypeArgument<T> {
    val typeUse: TypeUse
}

@GeneratedSdkApi
class AppliedArgument<T>(
    type: NamedTypeUse,
) : TypeArgument<T> {
    override val typeUse = type.use
}

/** A fully applied record with a known construction case. */
interface ConcreteRecord<T> : TypeArgument<T> {
    val appliedRecord: NamedTypeUse
    override val typeUse: TypeUse get() = appliedRecord.use
}

@GeneratedSdkApi
class AppliedRecord<T>(
    override val appliedRecord: NamedTypeUse,
) : ConcreteRecord<T>

@DslMarker
annotation class WriteDsl

/** The assignment operations shared by a setup and a partial contribution. */
@WriteDsl
interface Writes<T> {
    @GeneratedSdkApi
    fun assignGenerated(
        field: FieldPath,
        property: String,
        value: Any?,
    )
}

/** A nested contribution supplies only the named children. */
interface Contributions<T> : Writes<T> {
    @GeneratedSdkApi
    fun <V> openGenerated(
        field: FieldPath,
        owner: TypeDefinitionId,
        block: Contributions<V>.() -> Unit,
    )
}

/** A contribution retains presence independently of the value supplied, including null. */
data class Patch<T> internal constructor(
    val type: NamedTypeUse,
    internal val fields: Map<String, Assignment>,
)

internal sealed interface Assignment {
    data class Value(
        val value: Any?,
    ) : Assignment

    data class Nested(
        val owner: TypeDefinitionId,
        val fields: Map<String, Assignment>,
    ) : Assignment
}

fun <T> ConcreteRecord<T>.patch(body: Contributions<T>.() -> Unit): Patch<T> =
    Patch(appliedRecord, PatchBuilder<T>(appliedRecord.definition).collect(body))

private class PatchBuilder<T>(
    private val owner: TypeDefinitionId,
) : Contributions<T> {
    private val fields = mutableMapOf<String, Assignment>()

    fun collect(body: Contributions<T>.() -> Unit): Map<String, Assignment> {
        body()
        return fields.toMap()
    }

    override fun assignGenerated(
        field: FieldPath,
        property: String,
        value: Any?,
    ) {
        put(field, Assignment.Value(value))
    }

    override fun <V> openGenerated(
        field: FieldPath,
        owner: TypeDefinitionId,
        block: Contributions<V>.() -> Unit,
    ) {
        val nested = PatchBuilder<V>(owner).collect(block)
        if (nested.isNotEmpty()) put(field, Assignment.Nested(owner, nested))
    }

    private fun put(
        field: FieldPath,
        assignment: Assignment,
    ) {
        require(field.owner == owner) { "A contribution must belong to its target record." }
        val segment = field.path.segments.single() as PathSegment.FieldWrapper
        require(segment.name !in fields) { "Duplicate assignment for ${segment.name}." }
        fields[segment.name] = assignment
    }
}
