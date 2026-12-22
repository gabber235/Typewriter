package com.typewritermc.authoring

import com.typewritermc.checking.PartialSelection
import com.typewritermc.checking.TypedSelection
import skirout.editor.v1.expression.EvaluationDiagnostic
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

sealed interface Availability<out T> {
    data class Available<T>(
        val value: T,
    ) : Availability<T>

    data class Unavailable(
        val locations: List<ValueLocation>,
    ) : Availability<Nothing>

    data class Failed(
        val diagnostic: EvaluationDiagnostic,
    ) : Availability<Nothing>
}

/**
 * Reads editable authored content without requiring the entire resource to decode as a complete native value.
 *
 * [Availability.Unavailable] preserves locations that block a result; [Availability.Failed] carries an evaluation
 * failure. Generated drafts and collection projections retain [readContext] and must be read through that same
 * context, even when another observation has the same catalog generation.
 */
interface AuthoredReads {
    val catalog: CatalogGeneration
    val readContext: ReadContext

    fun <T> read(path: BoundPath<T>): Availability<T>

    fun <T> readRepresentation(
        path: BoundPath<*>,
        representation: TypeUse,
    ): Availability<T>

    /** The immediate owner in this observation, or null when there is no unique owner. */
    fun owner(resource: ResourceId): ResourceId?

    fun presence(path: BoundPath<*>): Availability<Boolean>

    fun binding(path: BoundPath<*>): Availability<DraftBinding>

    fun canonicalValueKey(path: BoundPath<*>): Availability<String>

    fun members(path: BoundCollectionPath): List<ItemId>

    fun <D> select(query: TypedSelection<D>): PartialSelection<D>
}

inline fun <T, R> Availability<T>.map(transform: (T) -> R): Availability<R> =
    when (this) {
        is Availability.Available -> Availability.Available(transform(value))
        is Availability.Unavailable -> this
        is Availability.Failed -> this
    }

/** The value, or null when it is unavailable or failed. */
fun <T> Availability<T>.orNull(): T? = (this as? Availability.Available)?.value

inline fun <T, R> Availability<T>.flatMap(transform: (T) -> Availability<R>): Availability<R> =
    when (this) {
        is Availability.Available -> transform(value)
        is Availability.Unavailable -> this
        is Availability.Failed -> this
    }
