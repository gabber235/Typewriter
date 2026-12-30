package com.typewritermc.realm.storage

import com.typewritermc.types.toSkir
import skirout.editor.v1.compiled_content.InstancePath
import skirout.editor.v1.event.ChainValue
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.typed_value.PortableValue
import skirout.kernel.v1.resource_id.ResourceId
import skirout.editor.v1.stored.StoredOutcome as WireOutcome

/**
 * The outcomes one engine still has to be told. [since] holds the last change each owner missed by joining after it, so
 * nobody is shown what happened before they were there.
 */
internal class StoredNotices private constructor(
    private val since: Map<String, Long>,
    private val waiting: MutableList<WireOutcome>,
) {
    constructor(owners: Set<String>, sequence: Long) : this(owners.associateWith { sequence }, mutableListOf())

    fun offer(outcome: StoredOutcome) {
        val owner = outcome.event.owner
        if ((since[owner] ?: return) >= outcome.change) return
        waiting +=
            WireOutcome(
                change = outcome.change,
                entry =
                    outcome.event.entry.resource
                        .toSkir(),
                path = InstancePath(segments = outcome.event.entry.path.segments),
                owner = DataValue.serializer.fromJsonCode(owner),
                refused = outcome.refusal,
                given =
                    outcome.event.given.map { (name, value) ->
                        ChainValue(name = name, value = PortableValue.serializer.fromJsonCode(value))
                    },
            )
    }

    /** What to tell now. Read it before the rows, so they hold everything these outcomes wrote. */
    fun drain(): List<WireOutcome> = waiting.toList().also { waiting.clear() }

    /** The same engine asking again, at [sequence]: who was there keeps what they still have to be told. */
    fun renew(
        owners: Set<String>,
        sequence: Long,
    ) = StoredNotices(owners.associateWith { since[it] ?: sequence }, waiting)
}
