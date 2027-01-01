package com.typewritermc.authoring.edit

import com.typewritermc.formula.values.changedValueRows
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The rows of [RecordValues][com.typewritermc.formula.values.RecordValues] a save wrote: each that differs between a
 * record's state before and the one the save gives it. A location is written when it lies at or under one of them. The
 * one definition of what a save wrote, for what refuses it and for what guards it.
 */
class WrittenRows private constructor(
    private val rows: Map<ResourceId, List<ValueLocation>>,
) {
    operator fun contains(location: ValueLocation): Boolean = rows[location.resource].orEmpty().any { location.isWithin(it) }

    companion object {
        /** The rows [changed] wrote over the records [before] gives. */
        fun of(
            before: (ResourceId) -> AuthoringRecord?,
            changed: Map<ResourceId, AuthoringRecord>,
        ): WrittenRows = WrittenRows(changed.mapValues { (id, record) -> changedValueRows(id, before(id), record) })
    }
}

/** Whether this path is [other] or sits under it. */
fun ValuePath.isWithin(other: ValuePath): Boolean =
    segments.size >= other.segments.size && segments.subList(0, other.segments.size) == other.segments

/** Whether this location is [other] or sits under it. */
fun ValueLocation.isWithin(other: ValueLocation): Boolean = resource == other.resource && path.isWithin(other.path)
