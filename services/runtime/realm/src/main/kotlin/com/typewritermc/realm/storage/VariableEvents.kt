package com.typewritermc.realm.storage

import com.typewritermc.events.RunsWhen
import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.FollowedValues
import com.typewritermc.formula.execution.ReadRow
import com.typewritermc.formula.execution.RowReader
import com.typewritermc.formula.execution.encodeRow
import com.typewritermc.formula.execution.mentions
import com.typewritermc.formula.execution.toldPlace
import com.typewritermc.formula.execution.without
import com.typewritermc.formula.values.FormulaRun
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Place
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.ToldOverrides
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import skirout.editor.v1.stored.StoredDeclaration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation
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
            val change = event.changes[address] as? StoredChange.Told
            val before = mapOf(address to change?.before) + subscription.before
            val after = mapOf(address to change?.after) + subscription.after
            subscription.entries.map { entry ->
                StoredDependent(key(entry, event, address), owners, after = after, before = before, asksWhatEnded = true)
            }
        }

    private fun key(
        entry: ResourceIdentity<*>,
        event: StoredInvalidation,
        address: StoredAddress,
    ) = PREFIX + JsonArray(listOf(entry.json(), JsonPrimitive(event.id), JsonPrimitive(address.encoded)))

    override suspend fun evaluate(
        work: StoredWork,
        view: StoredView,
    ) {
        val entry =
            Json
                .parseToJsonElement(work.key.removePrefix(PREFIX))
                .jsonArray
                .first()
                .copy()
        val published = load(view.publication, catalog)
        // Beside its row there can be what was told about that.
        val address = work.after.keys.single { it.wire().declaration is StoredDeclaration.ContentWrapper }
        // Asked before the row is read, which fails for keys of a type that is gone.
        val variable = (address.wire().declaration as StoredDeclaration.ContentWrapper).value.resource
        if (entry.resource.toSkir() !in published.subscribers[variable].orEmpty()) return
        val run = WriteRun(work.key, clock.instant())
        val now = clock.evaluationTime()
        // The book is asked about the player, while the entry rolls for this change.
        val asked = published.seenBy(view, now)
        val execution = published.seenBy(view, now, FormulaRun.Of(work.key))
        val (given, changes) =
            view.answered {
                val place = codec.place(address.wire())
                if (entry !in published.followers(place)) return@answered null
                val declaration = place.declaration as Declaration.Content
                val (before, after) =
                    listOf(work.before, work.after).map { view.left(published, execution, place, work, it[address]) }
                // Who follows what is saved reads that, whatever overrides make of it.
                val readsSaved = published.runsWhen(entry.resource.toSkir()) == RunsWhen.Saved
                val (toldBefore, toldAfter) =
                    listOf(work.before, work.after).map { rows -> if (readsSaved) null else toldPlace(place)?.let { told(it, rows) } }
                val given =
                    execution.changed(
                        place,
                        ReadRow(published.decode(declaration, before), toldBefore),
                        ReadRow(published.decode(declaration, after), toldAfter),
                    )
                val applies = given.protagonist == null || StoredFieldReads(asked, view).bookApplies(entry, given.reads)
                if (!applies) return@answered null
                // The condition is about this change, so a thing has the fields it had then. The changes find what is there now.
                val rows = RowsWithOneAsItWas(view.fieldRows, address, after)
                val told = if (readsSaved) emptyMap() else mapOf(place to toldAfter)
                val then = published.seenBy(view, now, FormulaRun.Of(work.key), rows, told)
                if (then.field(entry, VariableSubscriberFields.condition.path, given.reads) != true) return@answered null
                given to (execution.field(entry, VariableSubscriberFields.changes.path, given.reads) as? Changes ?: Changes.NONE)
            } ?: return
        view.followed(entry, given, run, published)
        view.make(changes, run, published)
    }

    private fun told(
        at: Place,
        rows: Map<StoredAddress, JsonElement?>,
    ): ToldOverrides? = rows[codec.wire(at).address()]?.let { codec.record(DataValue.serializer.fromJson(it)) as ToldOverrides }

    /**
     * The [row] that the change [work] is about found or left at [place], as it reads by now. Like a stored row, it is without
     * whatever ended since, and has the default as [execution] reads it for what that empties.
     */
    private fun StoredView.left(
        published: ExecutionValues,
        execution: ExecutionValues,
        place: Place,
        work: StoredWork,
        row: JsonElement?,
    ): DataValue {
        val codec = StoredCodec(published.catalog, published.bindings)
        val then = DataValue.serializer.fromJson(checkNotNull(row) { NO_DEFAULT })
        val mentions = codec.mentions(published, place, then)
        val gone = endedSince(work.earliest, mentions.flatMapTo(linkedSetOf()) { it.foundBy })
        if (gone.isEmpty()) return then
        val declaration = place.declaration as Declaration.Content
        val left = then.without(mentions, gone)?.let { published.decode(declaration, it) }
        return execution.filled(place, left)?.let { codec.encodeRow(published, place, it) } ?: DataValue.NULL
    }

    private companion object {
        const val PREFIX = "variable-event:"
        const val NO_DEFAULT = "The default of the variable cannot be read"
    }
}
