package com.typewritermc.engine.values.testing

import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toSkir
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.kernel.v1.resource_id.ResourceId as SkirResourceId

/**
 * This publication as the engine applies it while the records of [pending] are demanded but not loaded yet: reading one
 * of them is no answer ([NotLoaded]), and every other record reads as published.
 */
fun FormulaPublication.pending(vararg pending: String): EngineContent {
    val content = content()
    val values = checkNotNull(content.values)
    val held = pending.mapTo(hashSetOf()) { ResourceId(it).toSkir() }
    val records = PendingRecords(values.records, held)
    return object : EngineContent by content {
        override val values =
            PublishedValues(records, values.exports, values.catalog, values.bindings, values.formulas, values.contentTypes)
    }
}

/** [loaded] without the records of [pending], each of which reads as not loaded yet. */
private class PendingRecords(
    private val loaded: Map<SkirResourceId, AuthoringRecord>,
    private val pending: Set<SkirResourceId>,
) : AbstractMap<SkirResourceId, AuthoringRecord>() {
    override val entries get() = loaded.filterKeys { it !in pending }.entries

    override fun get(key: SkirResourceId): AuthoringRecord? =
        if (key in
            pending
        ) {
            throw NotLoaded("The record ${key.value}")
        } else {
            super.get(key)
        }

    override fun containsKey(key: SkirResourceId): Boolean = key !in pending && super.containsKey(key)
}
