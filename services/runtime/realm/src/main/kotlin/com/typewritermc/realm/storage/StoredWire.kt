package com.typewritermc.realm.storage

import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.stored.StoredKey
import skirout.editor.v1.stored.StoredOwner
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValuePath

/** Keep the group tag in the role column so the owner index always holds bare identity encodings. */
internal fun StoredPlace.address(): StoredAddress {
    require(keys.distinctBy { it.role }.size == keys.size) { "Duplicate stored key role" }
    val encoded =
        keys.associate { key ->
            require(key.role.isNotBlank())
            when (val owner = key.owner) {
                is StoredOwner.OneWrapper -> {
                    "1${key.role}" to setOf(owner.value.ownerKey())
                }

                is StoredOwner.GroupWrapper -> {
                    val members = owner.value.map { it.ownerKey() }.toSet()
                    require(members.size == owner.value.size) { "Duplicate group member" }
                    "g${key.role}" to members
                }

                is StoredOwner.Unknown -> {
                    error("Unknown stored owner")
                }
            }
        }
    return StoredAddress(StoredDeclaration.serializer.toJsonCode(declaration), encoded, ValuePath.serializer.toJsonCode(path))
}

internal fun DataValue.ownerKey(): String = DataValue.serializer.toJsonCode(this)

internal fun StoredAddress.wire(): StoredPlace =
    StoredPlace(
        declaration = StoredDeclaration.serializer.fromJsonCode(declaration),
        keys =
            keys
                .map { (role, members) ->
                    val values = members.map { DataValue.serializer.fromJsonCode(it) }
                    val owner =
                        when (role.first()) {
                            '1' -> StoredOwner.OneWrapper(values.single())
                            'g' -> StoredOwner.GroupWrapper(values)
                            else -> error("Unknown stored role")
                        }
                    StoredKey(role = role.drop(1), owner = owner)
                }.sortedBy { it.role },
        path = ValuePath.serializer.fromJsonCode(path),
    )
