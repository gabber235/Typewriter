package com.typewritermc.realm.storage

import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.stored.StoredKey
import skirout.editor.v1.stored.StoredKeyValue
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValuePath

/**
 * Each role says in its first letter what kind of key it is, so the owner index always holds bare identity encodings and
 * never what a plain key says.
 */
internal fun StoredPlace.address(): StoredAddress {
    require(keys.distinctBy { it.role }.size == keys.size) { "Duplicate stored key role" }
    val encoded =
        keys.associate { key ->
            require(key.role.isNotBlank())
            when (val value = key.value) {
                is StoredKeyValue.OneWrapper -> {
                    "1${key.role}" to setOf(value.value.ownerKey())
                }

                is StoredKeyValue.GroupWrapper -> {
                    val members = value.value.map { it.ownerKey() }.toSet()
                    require(members.size == value.value.size) { "Duplicate group member" }
                    "g${key.role}" to members
                }

                is StoredKeyValue.PlainWrapper -> {
                    "$PLAIN${key.role}" to setOf(value.value.ownerKey())
                }

                is StoredKeyValue.Unknown -> {
                    error("Unknown stored key")
                }
            }
        }
    return StoredAddress(StoredDeclaration.serializer.toJsonCode(declaration), encoded, ValuePath.serializer.toJsonCode(path))
}

/** The query this place is when it does not say one row for certain. */
internal fun StoredPlace.query(): StoredQuery =
    address().let { StoredQuery(it.declaration, it.keys, it.path, holding?.let(DataValue.serializer::toJson)) }

internal fun DataValue.ownerKey(): String = DataValue.serializer.toJsonCode(this)

internal fun StoredAddress.wire(): StoredPlace =
    StoredPlace(
        declaration = StoredDeclaration.serializer.fromJsonCode(declaration),
        keys =
            keys
                .map { (role, members) ->
                    val values = members.map { DataValue.serializer.fromJsonCode(it) }
                    val value =
                        when (role.first()) {
                            '1' -> StoredKeyValue.OneWrapper(values.single())
                            'g' -> StoredKeyValue.GroupWrapper(values)
                            PLAIN -> StoredKeyValue.PlainWrapper(values.single())
                            else -> error("Unknown stored role")
                        }
                    StoredKey(role = role.drop(1), value = value)
                }.sortedBy { it.role },
        path = ValuePath.serializer.fromJsonCode(path),
        holding = null,
    )
