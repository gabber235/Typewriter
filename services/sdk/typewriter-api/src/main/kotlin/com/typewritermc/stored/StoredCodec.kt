package com.typewritermc.stored

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.of
import com.typewritermc.identity.Identity
import com.typewritermc.identity.IdentityDefinition
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.stored.StoredKey
import skirout.editor.v1.stored.StoredOwner
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation

/** Uses the deployment's own record bindings for the same calls on the engine and the realm. */
class StoredCodec(
    private val catalog: CheckedCatalog,
    private val bindings: NativeBindingRegistry,
) {
    fun encode(value: Write): DataValue = encode(WriteDefinition.id, value)

    fun encode(value: GuardedWrite): DataValue = encode(GuardedWriteDefinition.id, value)

    fun encode(value: Stored): DataValue = encode(StoredDefinition.id, value)

    fun encode(value: Identity): DataValue = encode(IdentityDefinition.id, value)

    fun write(value: DataValue): Write = decode(WriteDefinition.id, value) as Write

    fun guarded(value: DataValue): GuardedWrite = decode(GuardedWriteDefinition.id, value) as GuardedWrite

    fun record(value: DataValue): Stored = decode(StoredDefinition.id, value) as Stored

    fun identity(value: DataValue): Identity = decode(IdentityDefinition.id, value) as Identity

    fun evaluate(
        call: DataValue,
        view: WriteEvaluation,
    ): EvaluatedWrite {
        val named = call as? DataValue.NamedWrapper ?: error("A stored call must be a named record")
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
