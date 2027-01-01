package com.typewritermc.realm.storage

import com.surrealdb.Surreal
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.session.EngineAdmissions
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.services.libs.utils.RetryPolicy
import com.typewritermc.stored.BeginEngineRun
import com.typewritermc.stored.Decision
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Stored
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import io.kotest.matchers.nulls.shouldNotBeNull
import kotlinx.coroutines.flow.flowOf
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.DataValue
import kotlin.time.Duration.Companion.milliseconds

/** A realm no player ever joined, and the runs of the engines that report to it. */
internal class QuietRealm(
    lease: AuthoringCatalogLease,
    val database: Surreal,
    val store: StoredRepository,
    val retries: Retries,
) {
    val codec = StoredCodec(lease.checked, lease.nativeBindings)
    private val writer = StoredWriter(store)
    private val sent = mutableMapOf<String, Long>()
    private val admissions = EngineAdmissions(store, retries) { codec.encode(it).ownerKey() }

    /** The realm starts with [engines] attached to it, or while its topology is still unknown when there are none. */
    suspend fun start(vararg engines: String) =
        admissions.follow(flowOf(null, engines.takeIf { it.isNotEmpty() }?.associateWith { "host" }))

    fun lifetime(id: String): String? = store.lifetime(codec.encode(engine(id)).ownerKey())

    /** [run] of [engine] begins, after it found that [after] reported before it. */
    suspend fun beginAs(
        engine: String,
        run: String,
        after: String? = null,
    ): Decision = submit(run, BeginEngineRun(engine(engine), run, after), engine)

    /** Stores [write] as [run] sends it, from [sender]. A run has submissions of its own, as a new state directory gives it. */
    suspend fun submit(
        run: String,
        write: GuardedWrite,
        sender: String?,
    ): Decision {
        val call = codec.encode(write)
        val owners = codec.identities(call).map { it.ownerKey() }.associateWith { store.lifetime(it).shouldNotBeNull() }
        val submission = StoredSubmission(run, checkNotNull(sent.merge(run, 1, Long::plus)))
        return writer
            .submit(submission, store.publication(), owners) {
                execute(codec, call, WriteRun.first(), reporter = sender?.let(::engine))
            }.await()
    }

    fun stored(place: StoredPlace): Stored? = store.get(place.address())?.let { codec.record(DataValue.serializer.fromJson(it)) }

    fun engine(id: String) = Engine(EngineId(id))
}

internal suspend fun quietRealm(
    publication: String? = "publication",
    body: suspend QuietRealm.() -> Unit,
) {
    val active = routeFixtureCatalog.activate("reports")
    active.owner.use {
        active.lease.use { lease ->
            TelemetryTestHarness.create().use { harness ->
                val retries = Retries(harness.telemetry, RetryPolicy.fixed(1.milliseconds))
                storedRows(publication) { database, store -> QuietRealm(lease, database, store, retries).body() }
            }
        }
    }
}
