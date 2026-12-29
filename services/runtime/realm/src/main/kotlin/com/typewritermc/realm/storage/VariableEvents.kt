package com.typewritermc.realm.storage

import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.FollowedValues
import com.typewritermc.formula.execution.RowReader
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Place
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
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
        val place = codec.place(address.wire())
        if (entry !in published.subscribers[(place.declaration as Declaration.Content).resource.toSkir()].orEmpty()) return
        val run = WriteRun(work.key, clock.instant())
        val now = clock.evaluationTime()
        // The book is asked about the player, while the entry rolls for this change.
        val asked = published.seenBy(view, now)
        val execution = published.seenBy(view, now, FormulaRun.Of(work.key))
        val (given, changes) =
            view.answered {
                val given = execution.change(place, work)
                val applies = given.protagonist == null || StoredFieldReads(asked, view).bookApplies(entry, given.reads)
                if (!applies) return@answered null
                // The condition is about this change, so a thing has the fields it had then. The changes find what is there now.
                val then = published.seenBy(view, now, FormulaRun.Of(work.key), view.rowsAfter(work))
                if (then.field(entry, VariableSubscriberFields.condition.path, given.reads) != true) return@answered null
                given to (execution.field(entry, VariableSubscriberFields.changes.path, given.reads) as? Changes ?: Changes.NONE)
            } ?: return
        view.followed(entry, given, run, published)
        view.make(changes, run, published)
    }

    /** What is stored now, except that the row [work] is about holds what its change left in it. */
    private fun StoredView.rowsAfter(work: StoredWork): RowReader {
        val (address, row) = work.after.entries.single()
        return RowsWithOneAsItWas(fieldRows, address, DataValue.serializer.fromJson(checkNotNull(row) { NO_DEFAULT }))
    }

    /** What the change of the row at [place] that [work] is about gives an entry that follows it. */
    private fun ExecutionValues.change(
        place: Place,
        work: StoredWork,
    ): FollowedValues {
        val address = work.after.keys.single()

        fun side(values: Map<StoredAddress, JsonElement?>): Any? {
            val row = checkNotNull(values[address]) { NO_DEFAULT }
            return decode(place.declaration as Declaration.Content, DataValue.serializer.fromJson(row))
        }
        return changed(place, before = side(work.before), after = side(work.after))
    }

    private companion object {
        const val PREFIX = "variable-event:"
        const val NO_DEFAULT = "The default of the variable cannot be read"
    }
}
