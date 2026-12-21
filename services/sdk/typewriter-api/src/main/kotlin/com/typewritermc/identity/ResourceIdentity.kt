package com.typewritermc.identity

import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType
import java.util.Collections

/** An instance address within a resource. Segment boundaries are part of the identity. */
@TypewriterType(id = "d22c9a37164b46c7b37ba3508f024823")
class InstancePath(segments: List<String> = emptyList()) {
    val segments: List<String> = Collections.unmodifiableList(segments.toList())

    override fun equals(other: Any?): Boolean = other is InstancePath && segments == other.segments
    override fun hashCode(): Int = segments.hashCode()
    override fun toString(): String = "InstancePath($segments)"
}

/** A resource and one of its instances, typed for the extension that consumes it. */
@TypewriterType(id = "81dd54265d4e4c37889b8c5c6e2d3340")
data class ResourceIdentity<out R : Resource>(
    val resource: ResourceId,
    val path: InstancePath = InstancePath(),
) : Identity
