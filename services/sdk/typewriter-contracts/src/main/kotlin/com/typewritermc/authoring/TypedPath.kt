package com.typewritermc.authoring

import com.typewritermc.types.ResourceId
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.requireValid
import com.typewritermc.types.toSkir
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath

/*
 * Value paths and locations are the generated Skir ValuePath, PathSegment and ValueLocation. A path addresses one value
 * within a resource or bound value by field name and stable collection item identity, so it survives reordering. The
 * helpers below build and extend them; requireValid checks paths and locations that enter from outside.
 */

/** The path of the whole resource or bound value. */
val ValuePath.Companion.root: ValuePath get() = ValuePath.partial()

/** The location of [path] within the resource identified by the author facing [resource] id. */
fun ValueLocation.Companion.of(
    resource: ResourceId,
    path: ValuePath = ValuePath.root,
): ValueLocation = ValueLocation(resource = resource.toSkir(), path = path)

fun ValueLocation.Companion.of(
    resource: skirout.kernel.v1.resource_id.ResourceId,
    path: ValuePath = ValuePath.root,
): ValueLocation = ValueLocation(resource = resource, path = path)

/**
 * A compact readable form of this path for messages and labels: field names joined by dots, `[id]` for a collection
 * item and `key` or `value` for the branch of a map row.
 */
val ValuePath.text: String
    get() =
        buildString {
            segments.forEach { segment ->
                when (segment) {
                    is PathSegment.FieldWrapper -> {
                        if (isNotEmpty()) append('.')
                        append(segment.value.name)
                    }

                    is PathSegment.ItemWrapper -> {
                        append('[').append(segment.value.id.value).append(']')
                    }

                    PathSegment.MAP_KEY -> {
                        append(".key")
                    }

                    PathSegment.MAP_VALUE -> {
                        append(".value")
                    }

                    else -> {
                        append(".unknown")
                    }
                }
            }
        }

val PathSegment.FieldWrapper.name: String get() = value.name

val PathSegment.ItemWrapper.id: ItemId get() = value.id

fun ValuePath.append(vararg segments: PathSegment): ValuePath = ValuePath(segments = this.segments + segments)

fun ValuePath.append(relative: ValuePath): ValuePath = ValuePath(segments = segments + relative.segments)

fun ValuePath.field(name: String): ValuePath = append(PathSegment.createField(name = name))

fun ValuePath.item(id: ItemId): ValuePath = append(PathSegment.createItem(id = id))

fun ValuePath.mapKey(): ValuePath = append(PathSegment.MAP_KEY)

fun ValuePath.mapValue(): ValuePath = append(PathSegment.MAP_VALUE)

fun ValueLocation.append(vararg segments: PathSegment): ValueLocation = copy(path = path.append(*segments))

fun ValueLocation.append(relative: ValuePath): ValueLocation = copy(path = path.append(relative))

fun ValueLocation.field(name: String): ValueLocation = copy(path = path.field(name))

fun ValueLocation.item(id: ItemId): ValueLocation = copy(path = path.item(id))

fun ValueLocation.mapKey(): ValueLocation = copy(path = path.mapKey())

fun ValueLocation.mapValue(): ValueLocation = copy(path = path.mapValue())

/** A field of a definition: where its value sits inside every resource of [owner]. */
interface FieldPath {
    val owner: TypeDefinitionId
    val path: ValuePath
}

class TypedPath<Owner, Value> internal constructor(
    override val owner: TypeDefinitionId,
    override val path: ValuePath,
    internal val expected: TypeUse,
) : FieldPath

/**
 * One value of one resource, or of the [copy] of it that these uses of reusable books make. Two paths to the same place that
 * expect the same type are equal. Only an engine binds a path in a copy, and nothing stores which one that is.
 */
class BoundPath<Value> internal constructor(
    val location: ValueLocation,
    val expected: TypeUse,
    val copy: List<String> = emptyList(),
) {
    override fun equals(other: Any?): Boolean =
        other is BoundPath<*> && location == other.location && expected == other.expected && copy == other.copy

    override fun hashCode(): Int = 31 * (31 * location.hashCode() + expected.hashCode()) + copy.hashCode()

    override fun toString(): String = (copy + "${location.resource.value}.${location.path.text}").joinToString("/")
}

/**
 * Every field this value names as a place for a value, in the order they are written. It reads the portable form alone,
 * so whoever holds the value finds the same fields without its Kotlin classes. An address that is none throws
 * [IllegalArgumentException].
 */
fun DataValue.boundPaths(): List<BoundPath<*>> =
    when (this) {
        is DataValue.NamedWrapper -> {
            if (value.actualType.definition == StandardTypes.BoundPath.id) listOf(boundPath()) else value.payload.boundPaths()
        }

        is DataValue.RecordWrapper -> {
            value.fields.flatMap { it.value.boundPaths() }
        }

        is DataValue.ListValueWrapper -> {
            value.items.flatMap { it.value.boundPaths() }
        }

        is DataValue.SetValueWrapper -> {
            value.items.flatMap { it.value.boundPaths() }
        }

        is DataValue.MapValueWrapper -> {
            value.rows.flatMap { it.key.boundPaths() + it.value.boundPaths() }
        }

        else -> {
            emptyList()
        }
    }

/** The address this value of a BoundPath type holds, or an [IllegalArgumentException] when it names no field. */
fun DataValue.NamedWrapper.boundPath(): BoundPath<*> {
    val at = requireNotNull(value.payload as? DataValue.ValueLocationWrapper) { "A bound path holds no location." }.value
    require(at.path.segments.isNotEmpty()) { "A bound path names a field, never a whole resource." }
    val expected = requireNotNull(value.actualType.arguments.singleOrNull()) { "A bound path takes one type." }
    return BoundPath<Any?>(at.requireValid(), expected)
}

class BoundCollectionPath internal constructor(
    val location: ValueLocation,
)

fun <O, V> TypedPath<O, V>.bind(
    resource: ResourceId,
    copy: List<String> = emptyList(),
): BoundPath<V> = BoundPath(ValueLocation.of(resource, path), expected, copy)

@GeneratedSdkApi
fun <O, V> typedPath(
    owner: TypeDefinitionId,
    path: ValuePath,
    expected: TypeUse,
): TypedPath<O, V> = TypedPath(owner, path, expected)

@GeneratedSdkApi
fun <V> boundPath(
    location: ValueLocation,
    expected: TypeUse,
): BoundPath<V> = BoundPath(location, expected)

@GeneratedSdkApi
fun boundCollectionPath(location: ValueLocation): BoundCollectionPath = BoundCollectionPath(location)
