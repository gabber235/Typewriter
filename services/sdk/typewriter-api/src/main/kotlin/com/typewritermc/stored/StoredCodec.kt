package com.typewritermc.stored

import com.typewritermc.authoring.BoundPath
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
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.declared
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.stored.StoredKey
import skirout.editor.v1.stored.StoredKeyValue
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.typed_value.PortableValue
import kotlin.reflect.KClass

/** What a stored call was given that can name a variable. */
data class StoredInputs(
    val resources: Set<ResourceId>,
    val changes: Set<Changes>,
)

/**
 * The identities whose lifetime this row has. A thing among its keys has none of its own, so those are the identities the
 * thing rests on.
 */
val StoredPlace.owners: List<DataValue>
    get() = identities.flatMap { it.restsOn() + it }.filterNot { it.isThing }.distinct()

/** Uses the deployment's own record bindings for the same calls on the engine and the realm. */
class StoredCodec(
    val catalog: CheckedCatalog,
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

    /** [value] as the field [into] takes it. A value that is not a whole one of that type throws. */
    fun fieldValue(
        into: BoundPath<*>,
        value: Any?,
    ): DataValue {
        val expected = type(into.expected)

        @Suppress("UNCHECKED_CAST")
        val encoded = (bindings.bind(expected) as NativeBinding<Any?>).encode(value)
        require(expected.complete(encoded) is CompletenessResult.Complete) { "The value for $into is not a complete one." }
        return encoded
    }

    /**
     * Captures all declared identity inputs that have a lifetime, including branches a local prediction did not reach. A
     * thing has none, and what it rests on is found inside it.
     */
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
        if (!value.isThing && catalog.isReadableAs(value.value.actualType.use, IdentityDefinition.id.use())) {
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
                    val value =
                        when (key) {
                            is Owner.One -> {
                                StoredKeyValue.OneWrapper(encode(key.identity))
                            }

                            is Owner.Group -> {
                                StoredKeyValue.GroupWrapper(
                                    key.identities.map { encode(it) }.sortedBy { DataValue.serializer.toJsonCode(it) },
                                )
                            }

                            is KeyValue.Plain -> {
                                StoredKeyValue.PlainWrapper(key.value)
                            }
                        }
                    StoredKey(role = role, value = value)
                },
            path = place.path,
            holding = null,
        )

    /** The place [wire] made this of. */
    fun place(wired: StoredPlace): Place =
        Place(
            when (val declaration = wired.declaration) {
                StoredDeclaration.PUBLISHED -> Declaration.Published
                is StoredDeclaration.DeclaredWrapper -> Declaration.Declared(declaration.value)
                is StoredDeclaration.ContentWrapper -> declaration.value.let { Declaration.Content(it.resource.toResourceId(), it.path) }
                else -> error("Unknown stored declaration")
            },
            wired.keys.associate { key ->
                key.role to
                    when (val value = key.value) {
                        is StoredKeyValue.OneWrapper -> Owner.One(identity(value.value))
                        is StoredKeyValue.GroupWrapper -> Owner.Group(value.value.mapTo(linkedSetOf(), ::identity))
                        is StoredKeyValue.PlainWrapper -> KeyValue.Plain(value.value)
                        is StoredKeyValue.Unknown -> error("Unknown stored key")
                    }
            },
            wired.path,
        )

    private fun type(id: TypeDefinitionId): CheckedType = type(id.use())

    private fun type(use: TypeUse): CheckedType =
        when (val type = catalog.resolve(use)) {
            is Resolution.Ready -> type.value
            is Resolution.Invalid -> error("Unavailable stored type $use")
        }

    /** [value], which is one of the type [id], as it is stored. */
    @Suppress("UNCHECKED_CAST")
    fun encode(
        id: TypeDefinitionId,
        value: Any,
    ) = (bindings.bind(type(id)) as NativeBinding<Any>).encode(value)

    /** The Kotlin value of [value], a whole one of the type [id]. Anything else throws. */
    fun decode(
        id: TypeDefinitionId,
        value: DataValue,
    ): Any = decode(type(id), value)

    private fun decode(
        expected: CheckedType,
        value: DataValue,
    ): Any {
        val admitted =
            expected.complete(value) as? CompletenessResult.Complete
                ?: throw IllegalArgumentException("Invalid stored payload for ${expected.use}")
        return requireNotNull(bindings.bind(expected).decode(admitted.value))
    }
}
