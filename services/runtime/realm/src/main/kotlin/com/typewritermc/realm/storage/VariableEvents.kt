package com.typewritermc.realm.storage

import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.identity.Protagonist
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
import skirout.editor.v1.stored.StoredOwner
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.time.Clock
import java.util.concurrent.CancellationException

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
            val before = mapOf(address to (event.before[address] ?: subscription.default))
            val after = mapOf(address to (event.changes[address] ?: subscription.default))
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
        val execution =
            published.withStoredRows(
                clock.evaluationTime(),
            ) { place -> view.fieldRow(place.address())?.let(DataValue.serializer::fromJson) }
        val change = Change(variable, address, work)
        val changes =
            view.answered {
                val inputs = execution.inputs(change)
                val applies = "protagonist" !in inputs || StoredFieldReads(execution, view).bookApplies(entry, inputs)
                if (applies && execution.field(entry, VariableSubscriberFields.condition.path, inputs) == true) {
                    execution.field(entry, VariableSubscriberFields.changes.path, inputs) as? Changes ?: Changes.NONE
                } else {
                    null
                }
            } ?: return
        view.follow(StoredEvent(entry.value, address.owners.singleOrNull()))
        val active = StoredCodec(published.catalog, published.bindings)
        view.execute(active, active.encode(changes), run, published, occurrence = true)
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
            decode(
                declaration,
                DataValue.serializer.fromJson(checkNotNull(values[change.address]) { "The default of the variable cannot be read" }),
            )
        return buildMap {
            put("value", side(change.work.after))
            put("previous", side(change.work.before))
            for (key in change.address.wire().keys) {
                val owner = (key.owner as? StoredOwner.OneWrapper)?.value?.let(codec::identity)
                if (owner is Protagonist) put("protagonist", owner)
            }
        }
    }

    private fun ExecutionValues.field(
        entry: ResourceId,
        path: ValuePath,
        inputs: Map<String, Any?>,
    ) = read(ValueLocation(resource = entry, path = path), inputs)

    /** What [read] gives, or null with this work refused when it cannot be answered. */
    private fun <T> StoredView.answered(read: () -> T): T? =
        try {
            read()
        } catch (failure: IllegalArgumentException) {
            refuse(failure)
        } catch (failure: IllegalStateException) {
            if (failure is CancellationException) throw failure
            refuse(failure)
        }

    private fun StoredView.refuse(failure: RuntimeException): Nothing? {
        require(false, failure.message ?: "The event cannot be evaluated")
        return null
    }

    private companion object {
        const val PREFIX = "variable-event:"
    }
}
