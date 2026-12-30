package com.typewritermc.types

import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.KSerializer
import kotlinx.serialization.MissingFieldException
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.descriptors.SerialDescriptor
import kotlinx.serialization.descriptors.buildClassSerialDescriptor
import kotlinx.serialization.descriptors.nullable
import kotlinx.serialization.encoding.CompositeDecoder
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.encoding.decodeStructure
import kotlinx.serialization.encoding.encodeStructure
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId as SkirResourceId

interface Resource

@Target(AnnotationTarget.CLASS)
@Retention(AnnotationRetention.BINARY)
annotation class ReferenceContract(
    val id: String,
)

@Target(AnnotationTarget.CLASS)
@Retention(AnnotationRetention.BINARY)
annotation class TypewriterRelationFamily(
    val id: String,
)

/** The owner holds its owned resources: each owned resource has one owner, and ownership never loops. */
@TypewriterRelationFamily(RESOURCE_OWNERSHIP_FAMILY_ID)
interface Owning : Acyclic

const val RESOURCE_OWNERSHIP_FAMILY_ID = "resource.ownership"

/** Following first endpoint to second endpoint never returns to the start. */
@TypewriterRelationFamily(ACYCLIC_RELATION_FAMILY_ID)
interface Acyclic

const val ACYCLIC_RELATION_FAMILY_ID = "relation.acyclic"

/** Says where content names a resource, such as a name in a formula. Nobody links two resources with it. */
@TypewriterRelationFamily(CONTENT_REFERENCE_FAMILY_ID)
interface Naming

const val CONTENT_REFERENCE_FAMILY_ID = "content.reference"

@Target(AnnotationTarget.CLASS)
@Retention(AnnotationRetention.BINARY)
annotation class DeletionPolicy(
    val onDelete: RelationDeletePolicy,
)

interface One<R : Resource>

interface Many<R : Resource>

interface RelationshipEndpoint<R : Resource, T : Resource>

@Target(AnnotationTarget.CLASS)
@Retention(AnnotationRetention.BINARY)
annotation class TypewriterGeneratedEndpoint(
    val relation: String,
    val slot: EndpointSlot,
    val requiresCollection: Boolean,
    /** Whether the contract is in the [Owning] family, so the first endpoint's resource owns the second's. */
    val owning: Boolean,
)

/**
 * An author facing link to [target]. Author types are kotlinx serializable through [TypewriterType], so the generated
 * [opposite] path is stored as its readable Skir JSON.
 */
@Serializable(with = RefSerializer::class)
data class Ref<Endpoint : RelationshipEndpoint<*, *>, out T : Resource>(
    val target: ResourceId,
    @Serializable(with = OppositePathSerializer::class)
    val opposite: ValuePath? = null,
    /** With one, [target] is a use of a reusable book, and this leads to what that inlet leads to in the copy of the use. */
    val inlet: ResourceId? = null,
) {
    /** Equal by [target] and [inlet]: [opposite] is how the link is stored, not what it names. */
    override fun equals(other: Any?): Boolean = other is Ref<*, *> && other.target == target && other.inlet == inlet

    override fun hashCode(): Int = 31 * target.hashCode() + inlet.hashCode()
}

/**
 * Stores a link as its target and, when it has them, its opposite path and inlet. When a link's target type has a star, as in
 * `Ref<E, Board<*>>`, no serializer exists for it, so this serializer never asks for one of either type argument.
 */
@OptIn(ExperimentalSerializationApi::class)
object RefSerializer : KSerializer<Ref<*, *>> {
    override val descriptor: SerialDescriptor =
        buildClassSerialDescriptor(checkNotNull(Ref::class.qualifiedName)) {
            element("target", ResourceId.serializer().descriptor)
            element("opposite", OppositePathSerializer.descriptor.nullable, isOptional = true)
            element("inlet", ResourceId.serializer().descriptor.nullable, isOptional = true)
        }

    override fun serialize(
        encoder: Encoder,
        value: Ref<*, *>,
    ) = encoder.encodeStructure(descriptor) {
        encodeSerializableElement(descriptor, 0, ResourceId.serializer(), value.target)
        if (value.opposite != null || shouldEncodeElementDefault(descriptor, 1)) {
            encodeNullableSerializableElement(descriptor, 1, OppositePathSerializer, value.opposite)
        }
        if (value.inlet != null || shouldEncodeElementDefault(descriptor, 2)) {
            encodeNullableSerializableElement(descriptor, 2, ResourceId.serializer(), value.inlet)
        }
    }

    override fun deserialize(decoder: Decoder): Ref<*, *> =
        decoder.decodeStructure(descriptor) {
            var target: ResourceId? = null
            var opposite: ValuePath? = null
            var inlet: ResourceId? = null
            while (true) {
                when (val index = decodeElementIndex(descriptor)) {
                    0 -> target = decodeSerializableElement(descriptor, 0, ResourceId.serializer())
                    1 -> opposite = decodeNullableSerializableElement(descriptor, 1, OppositePathSerializer)
                    2 -> inlet = decodeNullableSerializableElement(descriptor, 2, ResourceId.serializer())
                    CompositeDecoder.DECODE_DONE -> break
                    else -> throw SerializationException("Unexpected index $index in a stored link.")
                }
            }
            Ref<Nothing, Nothing>(target ?: throw MissingFieldException("target", descriptor.serialName), opposite, inlet)
        }
}

/** Decoding checks the path like every other entry point. */
private object OppositePathSerializer : SkirJsonSerializer<ValuePath>("skir.ValuePath", ValuePath.serializer) {
    override fun check(value: ValuePath): ValuePath = value.requireValid()
}

@Serializable
data class ResourceRecord<I, C>(
    val id: I,
    val content: C,
)

@JvmInline
@Serializable
@TypewriterString
value class ResourceId(
    val value: String,
) {
    init {
        require(value.isNotBlank()) { "Resource ids must not be blank." }
    }
}

/** The generated form of this author facing id, which generated values such as locations and links hold. */
fun ResourceId.toSkir(): SkirResourceId = SkirResourceId(value = value)

/** The author facing form of a generated resource id; rejects a blank id. */
fun SkirResourceId.toResourceId(): ResourceId = ResourceId(value)

/** The generated forms of these author facing ids, in order. */
fun Iterable<ResourceId>.toSkir(): List<SkirResourceId> = map(ResourceId::toSkir)

/** The author facing forms of these generated ids, in order; rejects a blank id. */
fun Iterable<SkirResourceId>.toResourceIds(): List<ResourceId> = map(SkirResourceId::toResourceId)

/** The author facing forms of these generated ids, in order; rejects a blank id. */
fun Sequence<SkirResourceId>.toResourceIds(): Sequence<ResourceId> = map(SkirResourceId::toResourceId)

/** What deleting the resource at one end of a link does to the resource at the other end. */
@Serializable
enum class RelationDeletePolicy {
    /** The delete is refused. */
    RESTRICT,

    /** The other resource is deleted too. */
    CASCADE,

    /** The other resource loses its link. */
    CLEAR,

    /**
     * The other resource loses the whole list item its link sits in, or only the link when no item holds it. For an item
     * that says nothing without its link; anything else an author wrote in the item is lost.
     */
    REMOVE_ITEM,
}
