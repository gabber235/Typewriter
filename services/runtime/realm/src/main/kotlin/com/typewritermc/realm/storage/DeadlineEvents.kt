package com.typewritermc.realm.storage

import com.typewritermc.events.DeadlineSubscriberFields
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.ReadRow
import com.typewritermc.formula.execution.variableRows
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Place
import com.typewritermc.stored.ServerOn
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.stored.serverOn
import com.typewritermc.stored.toldOverrides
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
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.concurrent.CancellationException
import kotlin.time.toJavaInstant
import kotlin.time.toKotlinInstant

/** How the event [entry] waits for what [variable] says. An event that moves to another variable waits as another one. */
internal data class DeadlineSubscription(
    val entry: ResourceIdentity<*>,
    val variable: ResourceId,
) {
    val encoded: String get() = PREFIX + JsonArray(listOf(entry.json(), JsonPrimitive(variable.value)))

    companion object {
        const val PREFIX = "deadline-event:"

        fun decode(encoded: String): DeadlineSubscription {
            val (entry, variable) = Json.parseToJsonElement(encoded.removePrefix(PREFIX)).jsonArray
            return DeadlineSubscription(entry.copy(), ResourceId(value = variable.jsonPrimitive.content))
        }
    }
}

/** The events that wait for a moment [variable] says, as they do in this publication. */
internal fun ExecutionValues.waitingFor(variable: ResourceId): List<DeadlineSubscription> =
    waiting[variable].orEmpty().flatMap(::copiesOf).map { DeadlineSubscription(it, variable) }

/** Those that wait for a moment the row at [place] says, which are of the same use as that row. */
internal fun ExecutionValues.waitingFor(place: Place): List<DeadlineSubscription> {
    val variable = (place.declaration as Declaration.Content).resource.toSkir()
    return waiting[variable].orEmpty().flatMap { copiesFor(it, variable, copyOf(place)) }.map { DeadlineSubscription(it, variable) }
}

/** The moment this event waits for while its variable reads as [row], which is none without one. */
internal fun DeadlineSubscription.moment(
    published: ExecutionValues,
    row: ReadRow,
): Instant? =
    row
        .takeUnless { it.isEmpty }
        ?.let { published.deadline(entry, variable, it) }
        ?.toJavaInstant()
        ?.truncatedTo(ChronoUnit.MILLIS)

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

    override val told get() = setOf(serverOn)

    /**
     * What a server told counts while that run of it is on, so when that changes, whatever waits for such a moment looks
     * again which one counts. A server that only says it is still on changes nothing.
     */
    override suspend fun changed(event: StoredInvalidation): List<StoredDependent> {
        val runs =
            event.changes
                .filterKeys { it.declaration == serverOn }
                .values
                .filterIsInstance<StoredChange.Told>()
        if (runs.all { runOf(it.before) == runOf(it.after) }) return emptyList()
        val published = load(repository.publication() ?: return emptyList(), catalog)
        if (published.waiting.keys.none(published.overriding::containsKey)) return emptyList()
        return told()
            .mapNotNull { row -> readable("What was told") { published.rowOfVariable(codec.place(row.wire())) } }
            .groupBy { (it.declaration as Declaration.Content).resource.toSkir() }
            .filterKeys(published.waiting::containsKey)
            .flatMap { (variable, places) ->
                val addresses = places.map { codec.wire(it).address() }
                checks(published, variable, addresses.associateWith(repository::get))
            }
    }

    /** Which run of a server the [row] says is on, or null without one. */
    private fun runOf(row: JsonElement?): String? = row?.let { (codec.record(DataValue.serializer.fromJson(it)) as ServerOn).run }

    /** Every row servers told something about. */
    private fun told(): Sequence<StoredAddress> =
        generateSequence(repository.rows(toldOverrides, null, TOLD_PAGE)) { page ->
            if (page.finished) null else repository.rows(toldOverrides, page.cursor, TOLD_PAGE)
        }.flatMap { it.rows.keys }

    private val serverOn by lazy { codec.wire(serverOn(ANY).place.copy(keys = emptyMap())).address().declaration }
    private val toldOverrides by lazy { codec.wire(toldOverrides(ANY).place).address().declaration }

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
        rows: Map<StoredAddress, JsonElement?>,
    ): List<StoredDependent> {
        val now = published.withStoredRows(now = null, stored = ViewRows(repository::get, repository::query))
        val held = repository.deadlines(rows.keys).associate { (it.address to it.subscription) to it.at }
        val candidates =
            rows.flatMap { (address, row) ->
                published.waitingFor(codec.place(address.wire())).map { Check(it, address, row) }
            }
        val refused = repository.refused(candidates.map { it.key })
        return candidates
            .filter { check ->
                check.key in refused ||
                    !check.agrees(
                        held[check.address to check.subscription.encoded],
                    ) { it.moment(published, now.reads(check.address, check.row)) }
            }.mapNotNull { check ->
                val owners = check.address.owners.associateWith { repository.lifetime(it) ?: return@mapNotNull null }
                StoredDependent(check.key, owners, after = mapOf(check.address to check.row))
            }
    }

    private class Check(
        val subscription: DeadlineSubscription,
        val address: StoredAddress,
        val row: JsonElement?,
    ) {
        val key = CHECK + pair(subscription.encoded, address.encoded)

        /** A deadline that cannot be read never agrees, so that the work of this check says why. */
        inline fun agrees(
            held: Instant?,
            moment: (DeadlineSubscription) -> Instant?,
        ): Boolean = readOr({ moment(subscription) == held }) { false }
    }

    /** What the [row] at [address] reads as by now, with what is told about it as [published] reads that. */
    private fun ExecutionValues.reads(
        address: StoredAddress,
        row: JsonElement?,
    ) = ReadRow(row?.let { decode(address, it) }, toldAt(codec.place(address.wire())))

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
        if (subscription !in published.waitingFor(codec.place(address.wire()))) return
        val rows = published.seenBy(view, clock.evaluationTime())
        val row = view.answered { rows.reads(address, view.get(address)) } ?: return
        val moments = view.answered { mapOf(encoded to subscription.moment(published, row)) } ?: return
        if (deadline == null || moments[encoded] != deadline.at) {
            view.arm(address, moments)
        } else {
            run(Passed(work, deadline, subscription, row), view, published)
        }
    }

    private class Passed(
        val work: StoredWork,
        val deadline: StoredDeadline,
        val subscription: DeadlineSubscription,
        val row: ReadRow,
    )

    private fun run(
        passed: Passed,
        view: StoredView,
        published: ExecutionValues,
    ) {
        val (address, entry) = passed.deadline.address to passed.subscription.entry
        val now = maxOf(clock.instant(), passed.deadline.at)
        val execution = published.seenBy(view, now.toKotlinInstant())
        val (given, changes) =
            view.answered {
                val given = execution.passed(codec.place(address.wire()), passed.row)
                // Nothing runs a moment twice, so unlike a change that a closed book ignores, this is said.
                check(given.protagonist == null || StoredFieldReads(execution, view).bookApplies(entry, given.reads)) {
                    "The book of ${published.nameOf(entry.resource.toSkir())} did not apply when its deadline passed"
                }
                given to (execution.field(entry, DeadlineSubscriberFields.changes.path, given.reads) as? Changes ?: Changes.NONE)
            } ?: return
        val run = WriteRun(passed.work.key, now)
        view.followed(entry, given, run, published)
        view.make(changes, run, published)
        val next = view.armed(address)?.get(passed.deadline.subscription)
        view.require(
            next == null || next == passed.deadline.at || next > now,
            "A deadline that passed cannot be set again to a time that has passed",
        )
    }

    private companion object {
        const val SCAN = "deadline-scan:"
        const val CHECK = "deadline-check:"
        const val TOLD_PAGE = 256

        /** Rows of one type share a declaration, whoever they are about. */
        val ANY = Engine(EngineId("any"))

        fun pair(
            first: String,
            second: String,
        ) = JsonArray(listOf(JsonPrimitive(first), JsonPrimitive(second))).toString()

        fun String.parts(): List<String> = Json.parseToJsonElement(this).jsonArray.map { it.jsonPrimitive.content }
    }
}

/** What the rows of [variable] are declared as. */
internal fun ExecutionValues.declarationOf(variable: ResourceId): String =
    StoredDeclaration.serializer.toJsonCode(
        StoredDeclaration.ContentWrapper(ValueLocation(resource = variable, path = variableRows(variable.toResourceId()).path)),
    )

/** The value [row] holds for the variable it is stored for. */
private fun ExecutionValues.decode(
    address: StoredAddress,
    row: JsonElement,
): Any? {
    val variable = (StoredDeclaration.serializer.fromJsonCode(address.declaration) as StoredDeclaration.ContentWrapper).value
    return decode(Declaration.Content(variable.resource.toResourceId(), variable.path), DataValue.serializer.fromJson(row))
}
