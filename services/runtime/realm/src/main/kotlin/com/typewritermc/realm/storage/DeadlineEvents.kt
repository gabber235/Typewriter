package com.typewritermc.realm.storage

import com.typewritermc.events.DeadlineSubscriberFields
import com.typewritermc.formula.execution.ExecutionValues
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
import skirout.kernel.v1.resource_id.ResourceId
import java.time.Clock
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.concurrent.CancellationException
import kotlin.time.toJavaInstant
import kotlin.time.toKotlinInstant

/** How the event [entry] waits for what [variable] says. An event that moves to another variable waits as another one. */
internal data class DeadlineSubscription(
    val entry: ResourceId,
    val variable: ResourceId,
) {
    val encoded: String get() = PREFIX + JsonArray(listOf(JsonPrimitive(entry.value), JsonPrimitive(variable.value)))

    companion object {
        const val PREFIX = "deadline-event:"

        fun decode(encoded: String): DeadlineSubscription {
            val (entry, variable) = Json.parseToJsonElement(encoded.removePrefix(PREFIX)).jsonArray.map { it.jsonPrimitive.content }
            return DeadlineSubscription(ResourceId(value = entry), ResourceId(value = variable))
        }
    }
}

/** The events that wait for a moment [variable] says, as they do in this publication. */
internal fun ExecutionValues.waitingFor(variable: ResourceId): List<DeadlineSubscription> =
    waiting[variable].orEmpty().map { DeadlineSubscription(it, variable) }

/** The moment this event waits for while its variable holds [value], which is none without one. */
internal fun DeadlineSubscription.moment(
    published: ExecutionValues,
    value: Any?,
): Instant? = value?.let { published.deadline(entry, variable, it) }?.toJavaInstant()?.truncatedTo(ChronoUnit.MILLIS)

/**
 * Runs the entries that wait for a moment a variable says, once when it has passed. The write that stored the value
 * scheduled them. An event that was published or edited later is scheduled by looking at every stored value once, and
 * asks its variable again before it runs, so it never acts on what an older publication said.
 */
internal class DeadlineEvents(
    private val repository: StoredRepository,
    private val codec: StoredCodec,
    private val catalog: RealmCatalogLease,
    private val clock: Clock,
    private val load: suspend (String, RealmCatalogLease) -> ExecutionValues,
) : StoredWorkPolicy {
    override fun accepts(key: String) = key.startsWith(DeadlineSubscription.PREFIX) || key.startsWith(CHECK)

    override suspend fun changed(event: StoredInvalidation): List<StoredDependent> = emptyList()

    override suspend fun deadlines(publication: String): Set<String> {
        val published = load(publication, catalog)
        return published.waiting.keys
            .flatMap(published::waitingFor)
            .mapTo(linkedSetOf()) { it.encoded }
    }

    override fun scanKeys(publication: String): Map<String, Set<String>> =
        mapOf(SCAN + pair(catalog.executionFingerprint, publication) to emptySet())

    /** Looks at the stored values of each variable that is waited for, one variable after another. */
    override suspend fun enumerate(
        scan: StoredScan,
        limit: Int,
    ): StoredSeedPage? {
        if (!scan.key.startsWith(SCAN)) return null
        val (executable, publication) = scan.key.removePrefix(SCAN).parts()
        val finished = StoredSeedPage(emptyList(), scan.cursor, true)
        if (executable != catalog.executionFingerprint || repository.publication() != publication) return finished
        val published = load(publication, catalog)
        val (reached, after) = scan.cursor?.parts() ?: listOf("", "")
        val variables =
            published.waiting.keys
                .sortedBy { it.value }
                .filter { it.value >= reached }
        val variable = variables.firstOrNull() ?: return finished
        val page = repository.rows(published.declarationOf(variable), after.takeIf { it.isNotEmpty() && variable.value == reached }, limit)
        val next =
            if (page.finished) {
                variables
                    .getOrNull(
                        1,
                    )?.let { pair(it.value, "") }
            } else {
                pair(variable.value, checkNotNull(page.cursor))
            }
        return StoredSeedPage(checks(published, variable, page.rows), next ?: scan.cursor, next == null)
    }

    /** The work that makes [rows] wait for what this publication says, where they do not already. */
    private fun checks(
        published: ExecutionValues,
        variable: ResourceId,
        rows: Map<StoredAddress, JsonElement>,
    ): List<StoredDependent> {
        val held = repository.deadlines(rows.keys).associate { (it.address to it.subscription) to it.at }
        val candidates =
            rows.flatMap { (address, row) ->
                published.waitingFor(variable).map { Check(it, address, row) }
            }
        val refused = repository.refused(candidates.map { it.key })
        return candidates
            .filter { it.key in refused || !it.agrees(published, held[it.address to it.subscription.encoded]) }
            .mapNotNull { check ->
                val owners = check.address.owners.associateWith { repository.lifetime(it) ?: return@mapNotNull null }
                StoredDependent(check.key, owners, after = mapOf(check.address to check.row))
            }
    }

    private class Check(
        val subscription: DeadlineSubscription,
        val address: StoredAddress,
        val row: JsonElement,
    ) {
        val key = CHECK + pair(subscription.encoded, address.encoded)

        /** A deadline that cannot be read never agrees, so that the work of this check says why. */
        fun agrees(
            published: ExecutionValues,
            held: Instant?,
        ): Boolean {
            try {
                return subscription.moment(published, published.decode(address, row)) == held
            } catch (_: IllegalArgumentException) {
                return false
            } catch (unreadable: IllegalStateException) {
                if (unreadable is CancellationException) throw unreadable
                return false
            }
        }
    }

    override suspend fun evaluate(
        work: StoredWork,
        view: StoredView,
    ) {
        val published = load(view.publication, catalog)
        val deadline = work.deadline
        val (encoded, address) =
            if (deadline != null) {
                deadline.subscription to deadline.address
            } else {
                val (subscription, address) = work.key.removePrefix(CHECK).parts()
                subscription to StoredAddress.decode(address)
            }
        val subscription = DeadlineSubscription.decode(encoded)
        if (subscription !in published.waitingFor(subscription.variable)) return
        val row = view.get(address)
        val moments =
            view.answered { mapOf(encoded to subscription.moment(published, row?.let { published.decode(address, it) })) } ?: return
        if (row == null || deadline == null || moments[encoded] != deadline.at) {
            view.arm(address, moments)
        } else {
            run(Passed(work, deadline, subscription, row), view, published)
        }
    }

    private class Passed(
        val work: StoredWork,
        val deadline: StoredDeadline,
        val subscription: DeadlineSubscription,
        val row: JsonElement,
    )

    private fun run(
        passed: Passed,
        view: StoredView,
        published: ExecutionValues,
    ) {
        val (address, entry) = passed.deadline.address to passed.subscription.entry
        val now = maxOf(clock.instant(), passed.deadline.at)
        val execution =
            published.withStoredRows(now.toKotlinInstant()) { place -> view.fieldRow(place.address())?.let(DataValue.serializer::fromJson) }
        val protagonist = address.protagonist(codec)
        val inputs =
            buildMap {
                put("value", published.decode(address, passed.row))
                protagonist?.let { put("protagonist", it) }
            }
        val changes =
            view.answered {
                // Nothing runs a moment twice, so unlike a change that a closed book ignores, this is said.
                check(protagonist == null || StoredFieldReads(execution, view).bookApplies(entry, inputs)) {
                    "The book of ${published.nameOf(entry)} did not apply when its deadline passed"
                }
                execution.field(entry, DeadlineSubscriberFields.changes.path, inputs) as? Changes ?: Changes.NONE
            } ?: return
        view.follow(StoredEvent(entry.value, address.owners.singleOrNull()))
        val active = StoredCodec(published.catalog, published.bindings)
        view.execute(active, active.encode(changes), WriteRun(passed.work.key, now), published, occurrence = true)
        val next = view.armed(address)?.get(passed.deadline.subscription)
        view.require(
            next == null || next == passed.deadline.at || next > now,
            "A deadline that passed cannot be set again to a time that has passed",
        )
    }

    private companion object {
        const val SCAN = "deadline-scan:"
        const val CHECK = "deadline-check:"

        fun pair(
            first: String,
            second: String,
        ) = JsonArray(listOf(JsonPrimitive(first), JsonPrimitive(second))).toString()

        fun String.parts(): List<String> = Json.parseToJsonElement(this).jsonArray.map { it.jsonPrimitive.content }
    }
}

/** What the rows of [variable] are declared as. */
private fun ExecutionValues.declarationOf(variable: ResourceId): String =
    StoredDeclaration.serializer.toJsonCode(
        StoredDeclaration.ContentWrapper(checkNotNull(export(variable)) { "The variable ${variable.value} keeps no value" }),
    )

/** The value [row] holds for the variable it is stored for. */
private fun ExecutionValues.decode(
    address: StoredAddress,
    row: JsonElement,
): Any? {
    val variable = (StoredDeclaration.serializer.fromJsonCode(address.declaration) as StoredDeclaration.ContentWrapper).value
    return decode(Declaration.Content(variable.resource.toResourceId(), variable.path), DataValue.serializer.fromJson(row))
}
