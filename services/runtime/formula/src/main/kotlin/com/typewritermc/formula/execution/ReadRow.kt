package com.typewritermc.formula.execution

import com.typewritermc.formula.values.ValueReads
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Thing
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Owner
import com.typewritermc.stored.Place
import com.typewritermc.stored.ToldOverrides
import com.typewritermc.stored.toldOverrides
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toSkir

/**
 * What a row of a variable reads as: what is [saved] in it, and what servers [told] their overrides make of that. Null is
 * nothing saved, and nothing told that still counts.
 */
class ReadRow(
    val saved: Any?,
    val told: ToldOverrides? = null,
) {
    /** Whether there is nothing here, so that every value is its default. */
    val isEmpty: Boolean get() = saved == null && told == null
}

/** The row of a variable at [place] as one identity, which is how a server tells of it. No override is about one whose key is a group. */
fun toldOf(place: Place): Identity? = if (place.keys.values.any { it is Owner.Group }) null else place.thing()

/** Where servers tell what overrides make of the row of a variable at [place], or null when none can. */
fun toldPlace(place: Place): Place? = toldOf(place)?.let { toldOverrides(it).place }

/** Where the row of the variable is that [place] tells about, or null when it tells of none that is published with these keys. */
internal fun ValueReads.toldAbout(place: Place): Place? {
    if (place.declaration != TOLD) return null
    val row = (place.keys.values.single() as Owner.One).identity as Thing<*>
    if (storedExport(row.variable.toSkir()) == null) return null
    val roles = variableKeys(row.variable).map { it.role }
    return if (row.keys.map { it.called }.toSet() == roles.toSet()) rowOf(row) else null
}

private val TOLD: Declaration = toldOverrides(Thing<Any?>(ResourceId("told"), emptyList())).place.declaration
