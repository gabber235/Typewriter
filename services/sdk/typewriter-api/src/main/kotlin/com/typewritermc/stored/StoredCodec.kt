package com.typewritermc.stored

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.of
import com.typewritermc.events.Event
import com.typewritermc.events.EventDefinition
import com.typewritermc.identity.Identity
import com.typewritermc.identity.IdentityDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.ResourceIdentityDefinition
import com.typewritermc.live.Live
import com.typewritermc.live.LiveDefinition
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.declared
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.stored.StoredKey
import skirout.editor.v1.stored.StoredOwner
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.typed_value.PortableValue
import kotlin.reflect.KClass

/** What a stored call was given that can name a variable. */
data class StoredInputs(
    val resources: Set<ResourceId>,
    val changes: Set<Changes>,
)

/** Uses the deployment's own record bindings for the same calls on the engine and the realm. */
class StoredCodec(
    private val catalog: CheckedCatalog,
    private val bindings: NativeBindingRegistry,
) {
    fun encode(value: Write): DataValue = encode(WriteDefinition.id, value)

    fun encode(value: GuardedWrite): DataValue = encode(GuardedWriteDefinition.id, value)

    fun encode(value: Stored): DataValue = encode(StoredDefinition.id, value)

    fun encode(value: Identity): DataValue = encode(IdentityDefinition.id, value)

    fun encode(value: Event): DataValue = encode(EventDefinition.id, value)

    fun encode(value: Live): DataValue = encode(LiveDefinition.id, value)

    fun live(value: DataValue): Live = decode(LiveDefinition.id, value) as Live

    fun event(value: DataValue): Event = decode(EventDefinition.id, value) as Event

    fun write(value: DataValue): Write = decode(WriteDefinition.id, value) as Write

    fun guarded(value: DataValue): GuardedWrite = decode(GuardedWriteDefinition.id, value) as GuardedWrite

    fun record(value: DataValue): Stored = decode(StoredDefinition.id, value) as Stored

    fun identity(value: DataValue): Identity = decode(IdentityDefinition.id, value) as Identity

    /** The Kotlin class of the values of type [id], or null when this deployment has none. */
    fun classOf(id: TypeDefinitionId): KClass<*>? =
        (catalog.resolve(id.use()) as? Resolution.Ready)?.let { bindings.bind(it.value).nativeClass }

    /** Whether the values of [declaration] end at a time of their own. */
    fun isDue(declaration: Declaration): Boolean =
        declaration is Declaration.Declared &&
            catalog.isReadableAs(TypeDefinitionId.declared(declaration.type).use(), DueDefinition.id.use())

    /** The variables and other resources [call] names, and the changes it carries, whichever branch would use them. */
    fun inputs(call: DataValue): StoredInputs {
        val resources = linkedSetOf<ResourceId>()
        val changes = linkedSetOf<Changes>()
        val pending = ArrayDeque(listOf(call))
        while (pending.isNotEmpty()) {
            val value = pending.removeFirst()
            pending.addAll(identityChildren(value))
            val named = value as? DataValue.NamedWrapper ?: continue
            when (named.value.actualType.definition) {
                ResourceIdentityDefinition.id -> resources += (identity(named) as ResourceIdentity<*>).resource
                ChangesDefinition.id -> changes += decode(ChangesDefinition.id, named) as Changes
            }
        }
        return StoredInputs(resources, changes)
    }

    /** Captures all declared identity inputs, including branches a local prediction did not reach. */
    fun identities(call: DataValue): Set<DataValue> {
        val result = linkedSetOf<DataValue>()
        val pending = ArrayDeque<DataValue>()
        pending.add(call)
        while (pending.isNotEmpty()) {
            val value = pending.removeFirst()
            if (value is DataValue.NamedWrapper) collectNamedIdentities(value, pending, result)
            pending.addAll(identityChildren(value))
        }
        return result
    }

    private fun collectNamedIdentities(
        value: DataValue.NamedWrapper,
        pending: ArrayDeque<DataValue>,
        result: MutableSet<DataValue>,
    ) {
        if (catalog.isReadableAs(value.value.actualType.use, IdentityDefinition.id.use())) {
            result += encode(identity(value))
        }
        if (value.value.actualType.definition == ChangesDefinition.id) {
            val changes = decode(ChangesDefinition.id, value) as Changes
            changes.inputs.values.forEach { encoded ->
                val saved = PortableValue.serializer.fromJsonCode(encoded)
                val checked = (catalog.resolve(saved.actualType) as Resolution.Ready).value
                val complete = checked.complete(saved.payload) as? CompletenessResult.Complete
                pending.add(requireNotNull(complete) { "Invalid captured identity input" }.value.value)
            }
        }
    }

    private fun identityChildren(value: DataValue): List<DataValue> =
        when (value) {
            is DataValue.NamedWrapper -> listOf(value.value.payload)
            is DataValue.RecordWrapper -> value.value.fields.map { it.value }
            is DataValue.ListValueWrapper -> value.value.items.map { it.value }
            is DataValue.SetValueWrapper -> value.value.items.map { it.value }
            is DataValue.MapValueWrapper -> value.value.rows.flatMap { listOf(it.key, it.value) }
            else -> emptyList()
        }

    fun evaluate(
        call: DataValue,
        view: WriteEvaluation,
    ): EvaluatedWrite {
        val named = call as? DataValue.NamedWrapper ?: error("Stored operation is unavailable")
        return if (catalog.isReadableAs(named.value.actualType.use, GuardedWriteDefinition.id.use())) {
            view.evaluate(guarded(call))
        } else {
            view.evaluate(write(call))
        }
    }

    fun wire(place: Place): StoredPlace =
        StoredPlace(
            declaration =
                when (val declaration = place.declaration) {
                    Declaration.Published -> {
                        StoredDeclaration.PUBLISHED
                    }

                    is Declaration.Declared -> {
                        StoredDeclaration.DeclaredWrapper(declaration.type)
                    }

                    is Declaration.Content -> {
                        StoredDeclaration.ContentWrapper(
                            ValueLocation.of(declaration.resource.toSkir(), declaration.path),
                        )
                    }
                },
            keys =
                place.keys.toSortedMap().map { (role, key) ->
                    val owner =
                        when (key) {
                            is Owner.One -> {
                                StoredOwner.OneWrapper(encode(key.identity))
                            }

                            is Owner.Group -> {
                                StoredOwner.GroupWrapper(
                                    key.identities.map { encode(it) }.sortedBy { DataValue.serializer.toJsonCode(it) },
                                )
                            }
                        }
                    StoredKey(role = role, owner = owner)
                },
            path = place.path,
        )

    private fun type(id: TypeDefinitionId) =
        when (val type = catalog.resolve(id.use())) {
            is Resolution.Ready -> type.value
            is Resolution.Invalid -> error("Unavailable stored type $id")
        }

    @Suppress("UNCHECKED_CAST")
    private fun encode(
        id: TypeDefinitionId,
        value: Any,
    ) = (bindings.bind(type(id)) as NativeBinding<Any>).encode(value)

    private fun decode(
        id: TypeDefinitionId,
        value: DataValue,
    ): Any {
        val expected = type(id)
        val admitted =
            expected.complete(value) as? CompletenessResult.Complete
                ?: throw IllegalArgumentException("Invalid stored payload for $id")
        return requireNotNull(bindings.bind(expected).decode(admitted.value))
    }
}
