package com.typewritermc.realm.storage

import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.toResourceId
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.time.Clock

/**
 * Runs the entries that subscribe to a variable, once for each change of it. The write that made the change named them,
 * so an entry published later never sees it. Each reads the values the change had, however late it runs.
 */
internal class VariableEvents(
    private val codec: StoredCodec,
    private val catalog: RealmCatalogLease,
    private val clock: Clock,
    private val load: suspend (String, RealmCatalogLease) -> ExecutionValues,
) : StoredWorkPolicy {
    override fun accepts(key: String) = key.startsWith(PREFIX)

    override suspend fun changed(event: StoredInvalidation): List<StoredDependent> =
        event.subscribers.flatMap { (address, subscription) ->
            val owners = event.lifetimes.filterKeys(address.owners::contains)
            if (owners.size != address.owners.size) return@flatMap emptyList()
            val before = mapOf(address to (subscription.before ?: event.before[address]))
            val after = mapOf(address to (subscription.after ?: event.changes[address]))
            subscription.entries.map { StoredDependent(key(it, event, address), owners, after = after, before = before) }
        }

    private fun key(
        entry: String,
        event: StoredInvalidation,
        address: StoredAddress,
    ) = PREFIX + JsonArray(listOf(JsonPrimitive(entry), JsonPrimitive(event.id), JsonPrimitive(address.encoded)))

    override suspend fun evaluate(
        work: StoredWork,
        view: StoredView,
    ) {
        val entry =
            ResourceId(
                value =
                    Json
                        .parseToJsonElement(work.key.removePrefix(PREFIX))
                        .jsonArray
                        .first()
                        .jsonPrimitive.content,
            )
        val published = load(view.publication, catalog)
        val address = work.after.keys.single()
        val variable = (StoredDeclaration.serializer.fromJsonCode(address.declaration) as StoredDeclaration.ContentWrapper).value
        if (entry !in published.subscribers[variable.resource].orEmpty()) return
        val run = WriteRun(work.key, clock.instant())
        val now = clock.evaluationTime()
        // The book is asked about the player, while the entry rolls for this change.
        val asked = published.seenBy(view, now)
        val execution = published.seenBy(view, now, FormulaRun.Of(work.key))
        val change = Change(variable, address, work)
        val changes =
            view.answered {
                val inputs = execution.inputs(change)
                val applies = "protagonist" !in inputs || StoredFieldReads(asked, view).bookApplies(entry, inputs)
                if (applies && execution.field(entry, VariableSubscriberFields.condition.path, inputs) == true) {
                    execution.field(entry, VariableSubscriberFields.changes.path, inputs) as? Changes ?: Changes.NONE
                } else {
                    null
                }
            } ?: return
        view.followed(entry, address.owners.singleOrNull(), run, published)
        view.make(changes, run, published)
    }

    private class Change(
        val variable: ValueLocation,
        val address: StoredAddress,
        val work: StoredWork,
    )

    /** What the fields of an entry read about [change]. */
    private fun ExecutionValues.inputs(change: Change): Map<String, Any?> {
        val declaration = Declaration.Content(change.variable.resource.toResourceId(), change.variable.path)

        fun side(values: Map<StoredAddress, JsonElement?>) =
            given(
                change.variable.resource,
                decode(
                    declaration,
                    DataValue.serializer.fromJson(checkNotNull(values[change.address]) { "The default of the variable cannot be read" }),
                ),
            )
        return buildMap {
            put("value", side(change.work.after))
            put("previous", side(change.work.before))
            change.address.protagonist(codec)?.let { put("protagonist", it) }
        }
    }

    private companion object {
        const val PREFIX = "variable-event:"
    }
}
