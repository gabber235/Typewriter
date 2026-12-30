package com.typewritermc.realm.storage

import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive

/** This copy of a resource as stored work names it: its id, and then each use that it is inside of. */
internal fun ResourceIdentity<*>.json(): JsonArray = JsonArray((listOf(resource.value) + path.segments).map(::JsonPrimitive))

internal fun JsonElement.copy(): ResourceIdentity<*> {
    val parts = jsonArray.map { it.jsonPrimitive.content }
    return ResourceIdentity<Resource>(ResourceId(parts.first()), InstancePath(parts.drop(1)))
}
