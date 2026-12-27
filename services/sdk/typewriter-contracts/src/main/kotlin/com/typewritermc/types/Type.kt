package com.typewritermc.types

import kotlinx.serialization.Serializable
import skirout.editor.v1.type_catalog.TypeUse

/**
 * A type held as a value, such as the value of a Definition of Type. Its scalar kind is `type`; content types it names
 * are declared on the resource that holds it.
 */
@JvmInline
@Serializable
value class Type(
    @Serializable(with = TypeUseSerializer::class) val use: TypeUse,
)

private object TypeUseSerializer : SkirJsonSerializer<TypeUse>("skir.TypeUse", TypeUse.serializer)
