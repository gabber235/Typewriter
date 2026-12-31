package com.typewritermc.realm.testing

import com.surrealdb.Surreal
import com.typewritermc.authoring.EditContext
import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.edit.AuthoringMutationPlan
import com.typewritermc.authoring.edit.AuthoringPlanRejected
import com.typewritermc.authoring.edit.digest
import com.typewritermc.authoring.edit.requiredExpectations
import com.typewritermc.formula.graph.GraphLimits
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.identity.PrincipalId
import com.typewritermc.operations.OperationInvocation
import com.typewritermc.operations.OperationOrigin
import com.typewritermc.operations.PreparationChoices
import com.typewritermc.realm.authoring.AuthoringLease
import com.typewritermc.realm.authoring.AuthoringSeed
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.authoring.InMemoryAuthoringViewStore
import com.typewritermc.realm.authoring.PinnedReads
import com.typewritermc.realm.authoring.RealmGraphTelemetry
import com.typewritermc.realm.authoring.RealmServices
import com.typewritermc.realm.checking.RealmCheckRuntime
import com.typewritermc.realm.checking.checkingServices
import com.typewritermc.realm.edit.AuthoringStorage
import com.typewritermc.realm.edit.COMMITS_KEPT
import com.typewritermc.realm.edit.EditAttempt
import com.typewritermc.realm.edit.MemoryAuthoringStorage
import com.typewritermc.realm.edit.Proposal
import com.typewritermc.realm.edit.RealmAuthoringOwner
import com.typewritermc.realm.edit.RealmStructureProvisioning
import com.typewritermc.realm.edit.SurrealAuthoringStorage
import com.typewritermc.realm.edit.WorkingViewEditContext
import com.typewritermc.realm.edit.propose
import com.typewritermc.realm.formula.commitRepairs
import com.typewritermc.realm.operation.RuntimeOperationPreparation
import com.typewritermc.realm.storage.MigrationResources
import com.typewritermc.realm.storage.openTestDatabase
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.setup.Setup
import com.typewritermc.testkit.CatalogEncoder
import com.typewritermc.testkit.setup.SetupApplier
import com.typewritermc.types.toResourceIds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import skirout.editor.v1.authoring.AdmissionWindow
import skirout.editor.v1.authoring.AuthoringCommit
import skirout.editor.v1.authoring.AuthoringCommitId
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.CommitPreparedEditRequest
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.EditSubmission
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring.QueryAuthoringSubmissionResponse
import skirout.editor.v1.authoring.RelationProjectionDelta
import skirout.editor.v1.authoring.UndoAuthoringCommitRequest
import skirout.editor.v1.authoring.UndoAuthoringCommitResponse
import skirout.editor.v1.checking.FindingSet
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.kernel.v1.resource_id.ResourceId
import java.time.Instant
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference
import skirout.kernel.v1.principal_id.PrincipalId as SkirPrincipalId

/** Where a [RealmFixture] saves authoring: in memory, or in an embedded SurrealDB with the Realm schema. */
enum class RealmStorage { Memory, Surreal }

/** An embedded SurrealDB named [name], with the Realm schema loaded. */
internal fun realmDatabase(name: String = "realm"): Surreal =
    Surreal().apply {
        openTestDatabase(name)
        MigrationResources().loadRealmSchema().forEach { query(it.script).take(0) }
    }

/** The user a fixture commits as unless a test names another caller. */
internal val AUTHOR = SkirPrincipalId(kind = PrincipalId.USER, id = "author")

/** The Realm itself, which provisions its structure. */
private const val REALM_ID = "realm"

/** The attempt of [caller] to submit [edit] as [submission], as the commit route makes it from a request. */
internal fun editAttempt(
    edit: PreparedEdit,
    submission: EditSubmission,
    caller: SkirPrincipalId = AUTHOR,
): EditAttempt =
    EditAttempt.of(
        caller,
        submission,
        CommitPreparedEditRequest(edit = edit, submission = submission).digest(),
    )

/** A submission named [key] on [window] that asks for the whole state back, as an editor sends one. */
internal fun submissionOf(
    key: SubmissionKey,
    window: AdmissionWindow,
    reply: AuthoringScope = AuthoringScope.WHOLE,
) = EditSubmission(key = key.value, window = window, initiatedBy = null, participants = emptyList(), reply = reply)

/** Saves [resources] as one write, as content no author committed. */
internal fun SurrealAuthoringStorage.storeSeed(resources: Map<ResourceId, AuthoringRecord>) {
    if (resources.isEmpty()) return
    val plan =
        AuthoringMutationPlan(resources, emptySet(), RelationProjectionDelta(removals = emptyList(), created = emptyList()), emptySet())
    val before = log()
    val log = before.next(COMMITS_KEPT)
    val attempt =
        editAttempt(
            PreparedEdit.partial(),
            submissionOf(SubmissionKey("fixture-seed"), before.window),
            SkirPrincipalId(kind = PrincipalId.REALM, id = REALM_ID),
        )
    val commit =
        AuthoringCommit(
            id = AuthoringCommitId(value = "fixture-seed"),
            position = log.position,
            actor = attempt.actor,
            committedAt = Instant.EPOCH,
            changes = emptyList(),
            undoes = null,
        )
    persistAtomic(plan, commit, attempt, log)
}

/**
 * The operation preparation over [subjects] that writes into this edit, as an operation's prepare callback receives it.
 * [origin] is the operation's origin when it has one, and [name] labels the invocation.
 */
internal fun WorkingViewEditContext.operationPreparation(
    subjects: List<ResourceId>,
    origin: OperationOrigin? = null,
    name: String = "operation",
): RuntimeOperationPreparation {
    val targets = subjects.toResourceIds()
    val invocation = origin?.let { OperationInvocation(name, targets, it) } ?: OperationInvocation(name, targets)
    return RuntimeOperationPreparation(invocation, PreparationChoices(), this)
}

/**
 * A started Realm without the network: the catalog it activates, the root and sections Realm start provisions, and
 * the commit path an author's edits go through. Content of real types comes from setups, committed the way an author
 * commits; content only a [DefinitionCatalog] declares is committed with [commit] or seeded by hand.
 */
class RealmFixture private constructor(
    private val database: Surreal?,
    private var catalog: FixtureCatalog,
    private val storage: AuthoringStorage,
    private val services: RealmServices = checkingServices(),
    countsRuns: Boolean = false,
    private val graphLimits: GraphLimits = GraphLimits(),
    private val commitsKept: Int = COMMITS_KEPT,
    private val newId: () -> String = { UUID.randomUUID().toString() },
) : AutoCloseable {
    private val authors = mutableListOf<RealmAuthor>()
    private var activation: AutoCloseable? = null
    private var runtime: RealmCheckRuntime? = null

    /** Where the realm's commits log, read back in tests. A restart keeps it. */
    internal val telemetry = TelemetryTestHarness.create()

    /** What each operation's graph reads did, recorded in [telemetry] as a running Realm records it. */
    private val graphWork = RealmGraphTelemetry(telemetry.telemetry)

    private val repairFault = AtomicReference<RepairFault?>()

    /** How long commits spent reading the query graph to find their realm owned writes so far, in nanoseconds. */
    internal val bindingNanos = AtomicLong()

    /** What the realm's query graph gained in each operation, kept only for a realm built to count runs. */
    private val runs = if (countsRuns) GraphRuns(graphWork) else null

    /**
     * What the realm's query graph gained in each operation, as its work lists it. A restart keeps counting. Only a realm
     * built with `countsRuns` keeps it, since it holds every key the graph ever recomputed.
     */
    internal val graphRuns: GraphRuns
        get() = checkNotNull(runs) { "This realm does not count runs: build it with countsRuns = true to read them." }

    /**
     * Runs [block] on reads pinned to the current view, reading as a check would: what they make again counts in
     * [graphRuns] when the realm counts runs.
     */
    internal fun <T> pinListed(block: (PinnedReads) -> T): T =
        runs?.listing { work -> views.pin(work).use(block) } ?: GraphWork.counted({}) { work -> views.pin(work).use(block) }

    private var generations = 0
    private var edits = 0

    lateinit var views: InMemoryAuthoringViewStore
        private set
    internal lateinit var owner: RealmAuthoringOwner
        private set

    /** The commits this realm told others about, oldest first, those of its setup and provisioning included. */
    internal val announced = mutableListOf<AuthoringCommit>()

    /** The check findings committed replies carry, as the Realm reads them from its check runtime; none by default. */
    internal var findings: () -> List<FindingSet> = { emptyList() }

    /**
     * The realm's check runtime on real threads, started on first use as Realm start starts it: from then on every
     * commit runs a check pass. A restart starts a new one on first use.
     */
    internal val checks: RealmCheckRuntime
        get() =
            runtime ?: RealmCheckRuntime(views, telemetry = telemetry.telemetry).also { runtime = it }.apply {
                hearHints(this)
                start()
            }

    private val hintCount = AtomicInteger()
    private var hintListener: Job? = null

    /** How many finding hints the check runtimes sent so far. A restart keeps counting. */
    internal val hints: Int get() = hintCount.get()

    private fun hearHints(runtime: RealmCheckRuntime) {
        hintListener =
            CoroutineScope(Dispatchers.Unconfined).launch(start = CoroutineStart.UNDISPATCHED) {
                runtime.findingChanges.collect { hintCount.incrementAndGet() }
            }
    }

    /**
     * Commits [intents] as one edit that must commit. Every commit starts a check pass; once the realm's own checks
     * run, this waits until they settled.
     */
    internal suspend fun commitChecked(vararg intents: EditIntent) {
        commit(*intents).shouldBeCommitted()
        runtime?.drain()
    }

    /**
     * Makes the next commit's realm owned writes fail with [failure]: before the names are bound, or after, once the
     * writes that would follow are known.
     */
    internal fun failNextRepair(
        failure: Throwable,
        afterBinding: Boolean = false,
    ) = repairFault.set(RepairFault(failure, afterBinding))

    /** The bodies of the log records the realm emitted so far. */
    internal fun logLines(): List<String> = telemetry.finishedLogs().map { it.bodyValue?.asString().orEmpty() }

    /** Reads the saved authoring from storage again, as the Realm does after a failed persist. */
    internal fun reloadFromStorage() = views.invalidate(storage::readCoherent)

    /**
     * Saves [records] by hand, past admission, and reads storage again: content no author could commit, such as a
     * value an older catalog accepted. Needs memory storage.
     */
    internal fun saveByHand(records: Map<ResourceId, AuthoringRecord>) {
        val memory = storage as MemoryAuthoringStorage
        memory.seed = AuthoringSeed(memory.seed.resources + records)
        reloadFromStorage()
    }

    /** Saved resources by id, as the Realm reads them now. */
    val resources: Map<ResourceId, AuthoringRecord> get() = views.read { it.resources }

    /** The generation of the catalog the Realm runs now, which every prepared edit names. */
    val generation: CatalogGeneration get() = views.read { it.catalog.generation }

    /** The single saved resource of [type], such as the root or a section the Realm provisioned. */
    fun singleOf(type: TypeDefinitionId): ResourceId = resources.typesOf(type).single()

    /** Encodes native values with the current catalog. */
    val encoder: CatalogEncoder get() = views.read { CatalogEncoder(it.catalog.checked, it.catalog.nativeBindings) }

    /**
     * Starts the Realm again on saved authoring, as a new activation does: the catalog is activated anew, from
     * [catalog] when given, and missing sections are provisioned.
     */
    suspend fun restart(catalog: FixtureCatalog = this.catalog) {
        this.catalog = catalog
        closeViews()
        val active = catalog.activate("realm-${++generations}")
        activation = active.owner
        views = InMemoryAuthoringViewStore(active.lease, storage.readCoherent(), services, runs ?: graphWork, graphLimits)
        val binding = views.commitRepairs()
        owner =
            RealmAuthoringOwner(
                storage,
                views,
                findings = { findings() },
                telemetry.telemetry,
                committed = announced::add,
                kept = commitsKept,
            ) { saved, candidate, changed, work ->
                val fault = repairFault.getAndSet(null)
                if (fault?.afterBinding == false) throw fault.failure
                val started = System.nanoTime()
                binding.intents(saved, candidate, changed, work).also {
                    bindingNanos.addAndGet(System.nanoTime() - started)
                    if (fault != null) throw fault.failure
                }
            }
        provision()
    }

    /** Ensures the root and one instance of every section type, as Realm start does; a catalog without a root has none. */
    suspend fun provision() = RealmStructureProvisioning(owner, REALM_ID, newId).ensure(views)

    /**
     * Commits [setup] as one author edit and returns its handles; a refused setup throws its problems. Several setups
     * compose with `+` into one, whose handles pair theirs and whose shared parts are created once.
     */
    suspend fun <H> withSetup(setup: Setup<H>): H {
        SetupApplier(FixtureSetupEditor(this)).apply(setup)
        return setup.handles
    }

    /** Deletes what [setup] created as one author edit, as [SetupApplier.remove] does. */
    suspend fun withoutSetup(setup: Setup<*>) = SetupApplier(FixtureSetupEditor(this)).remove(setup)

    /** Changes what [from] created into what [to] describes as one author edit, as [SetupApplier.change] does. */
    suspend fun changeSetup(
        from: Setup<*>,
        to: Setup<*>,
    ) = SetupApplier(FixtureSetupEditor(this)).change(from, to)

    /** The window each save was first sent on. A resend repeats its request, so it stays on that window. */
    private val windows = ConcurrentHashMap<SubmissionKey, AdmissionWindow>()

    /** Commits [edit] as the save attempt [submission] through the Realm's admission, as the commit route does. */
    suspend fun commit(
        edit: PreparedEdit,
        submission: SubmissionKey = SubmissionKey(UUID.randomUUID().toString()),
    ): CommitPreparedEditResponse = commit(edit, submissionOf(submission, windows.computeIfAbsent(submission) { owner.window }))

    /** Commits [edit] exactly as [submission] says, as [caller]. */
    internal suspend fun commit(
        edit: PreparedEdit,
        submission: EditSubmission,
        caller: SkirPrincipalId = AUTHOR,
    ): CommitPreparedEditResponse = owner.commit(edit, editAttempt(edit, submission, caller))

    /** What became of saving [edit] as [submission], asked as the lookup route does. */
    internal suspend fun lookup(
        edit: PreparedEdit,
        submission: EditSubmission,
        caller: SkirPrincipalId = AUTHOR,
    ): QueryAuthoringSubmissionResponse =
        owner.submission(
            caller,
            SubmissionKey(submission.key),
            submission.window,
            CommitPreparedEditRequest(edit = edit, submission = submission).digest(),
        )

    /** Takes [commit] back as [caller], as the undo route does. */
    internal suspend fun undo(
        commit: AuthoringCommitId,
        submission: EditSubmission = submissionOf(SubmissionKey(UUID.randomUUID().toString()), owner.window),
        caller: SkirPrincipalId = AUTHOR,
    ): UndoAuthoringCommitResponse {
        val request = UndoAuthoringCommitRequest(commit = commit, submission = submission)
        return owner.undo(commit, EditAttempt.of(caller, submission, request.digest()))
    }

    /** Every remembered commit, newest first. */
    internal suspend fun history(): List<AuthoringCommit> = owner.history(before = null, limit = COMMITS_KEPT)

    /**
     * Commits [intents] as an editor sends them: one edit on the current state, guarded by exactly the expectations
     * admission requires for it. An edit the planner refuses goes out unguarded, so admission reports its problems.
     */
    suspend fun commit(vararg intents: EditIntent): CommitPreparedEditResponse = commit(prepare(intents.toList()))

    /**
     * Commits what [block] writes through the Realm's edit context, as an operation does. A write the context refuses
     * while it is made comes back as the same rejection admission gives.
     */
    internal suspend fun commit(block: suspend WorkingViewEditContext.() -> Unit): CommitPreparedEditResponse {
        val edit =
            try {
                views.capture().use { lease ->
                    WorkingViewEditContext(lease.root, "edit:${++edits}").run {
                        block()
                        finish()
                    }
                }
            } catch (refused: AuthoringPlanRejected) {
                return CommitPreparedEditResponse.RejectedErrorWrapper(refused.problems)
            }
        return commit(edit)
    }

    /**
     * Runs one operation over [subjects] inside a commit, as an operation's prepare callback does, and commits what it
     * writes. [origin] is the operation's origin when it has one.
     */
    internal suspend fun operate(
        subjects: List<ResourceId>,
        origin: OperationOrigin? = null,
        block: suspend RuntimeOperationPreparation.() -> Unit,
    ): CommitPreparedEditResponse = commit { operationPreparation(subjects, origin).block() }

    /** [intents] as one prepared edit on the current state, with the expectations admission requires. */
    fun prepare(intents: List<EditIntent>): PreparedEdit =
        views.read { view ->
            val edit = PreparedEdit(catalog = view.catalog.generation, expectations = emptyList(), intents = intents)
            when (val proposed = view.propose(edit, GraphOperation.PREVIEW_JUDGE)) {
                is Proposal.Refused -> {
                    edit
                }

                is Proposal.Accepted -> {
                    val plan = proposed.view.catalog.use { proposed.plan }
                    edit.copy(expectations = view.facts.requiredExpectations(edit, plan))
                }
            }
        }

    /**
     * The saved relation rows of [contract], each as its row id with the first and second resource it joins. Only a
     * fixture that saves into SurrealDB stores relation rows.
     */
    internal fun relationRows(contract: RelationId): Set<StoredRelationRow> =
        checkNotNull(database) { "Relation rows need a Realm that saves into SurrealDB." }
            .query("SELECT id, in, out FROM resource_relation WHERE contract = \$contract;", mapOf("contract" to contract.value))
            .take(0)
            .getArray()
            .mapTo(linkedSetOf()) { row ->
                val value = row.getObject()
                StoredRelationRow(
                    row =
                        value
                            .get("id")
                            .getRecordId()
                            .id.string,
                    first =
                        ResourceId(
                            value =
                                value
                                    .get("in")
                                    .getRecordId()
                                    .id.string,
                        ),
                    second =
                        ResourceId(
                            value =
                                value
                                    .get("out")
                                    .getRecordId()
                                    .id.string,
                        ),
                )
            }

    /**
     * A second author who loaded the saved state now. Edits they prepare later still start from that state, as an
     * open editor's do, so a change another author committed in between surfaces as a conflict.
     */
    fun asUser(name: String): RealmAuthor = RealmAuthor(name, views.capture()).also(authors::add)

    override fun close() {
        closeViews()
        database?.close()
        telemetry.close()
    }

    private fun closeViews() {
        runtime?.close()
        runtime = null
        hintListener?.cancel()
        hintListener = null
        authors.forEach(RealmAuthor::close)
        authors.clear()
        if (::views.isInitialized) views.close()
        activation?.close()
        activation = null
    }

    /** One author's editor: it prepares edits from the saved state it loaded and commits them as that author. */
    inner class RealmAuthor internal constructor(
        val name: String,
        private val lease: AuthoringLease,
    ) : AutoCloseable {
        private var edits = 0

        /** The prepared edit [block] writes, with the expectations admission checks against the loaded state. */
        suspend fun edit(block: suspend EditContext.() -> Unit): PreparedEdit = prepared { block() }

        suspend fun commit(block: suspend EditContext.() -> Unit): CommitPreparedEditResponse = this@RealmFixture.commit(edit(block))

        /** The prepared edit one operation over [subjects] writes, as its prepare callback runs it on the state this author loaded. */
        internal suspend fun operate(
            subjects: List<ResourceId>,
            block: suspend RuntimeOperationPreparation.() -> Unit,
        ): PreparedEdit = prepared { operationPreparation(subjects).block() }

        /** The prepared edit [block] writes into one fresh edit context on the loaded state. */
        private suspend fun prepared(block: suspend WorkingViewEditContext.() -> Unit): PreparedEdit =
            WorkingViewEditContext(lease.root, "$name:${++edits}").run {
                block()
                finish()
            }

        override fun close() = lease.close()
    }

    private class RepairFault(
        val failure: Throwable,
        val afterBinding: Boolean,
    )

    companion object {
        /**
         * A provisioned Realm on [catalog], saving into [storage]; it keeps [graphRuns] when it [countsRuns]. [newId] names
         * the root, the sections and the values of the game it provisions, at random unless a caller needs the same ones again.
         */
        suspend fun core(
            storage: RealmStorage = RealmStorage.Memory,
            catalog: RealmCatalog = RealmCatalog(),
            countsRuns: Boolean = false,
            newId: () -> String = { UUID.randomUUID().toString() },
        ): RealmFixture {
            val database =
                when (storage) {
                    RealmStorage.Memory -> null
                    RealmStorage.Surreal -> realmDatabase()
                }
            return start(
                RealmFixture(
                    database,
                    catalog,
                    database?.let(::SurrealAuthoringStorage) ?: MemoryAuthoringStorage(),
                    countsRuns = countsRuns,
                    newId = newId,
                ),
            )
        }

        /**
         * A Realm on [catalog] that starts with [seed] already saved, for rules only types no extension declares
         * reach, or content no author could commit. [storage] holds the seed and can fail on purpose. It keeps [graphRuns]
         * when it [countsRuns].
         */
        internal suspend fun of(
            catalog: DefinitionCatalog,
            seed: Map<ResourceId, AuthoringRecord> = emptyMap(),
            storage: MemoryAuthoringStorage = MemoryAuthoringStorage(AuthoringSeed(seed)),
            services: RealmServices = checkingServices(),
            countsRuns: Boolean = false,
        ): RealmFixture = start(RealmFixture(null, catalog, storage, services, countsRuns))

        /**
         * A Realm on [catalog] whose authoring is saved in an embedded SurrealDB with the Realm schema, starting with
         * [seed] already saved, as [of] does in memory. [graphLimits] bound its query graph, so a test can make a graph
         * forget changes a realm logs only past a size no test reaches, and [commitsKept] is how many commits it remembers.
         */
        suspend fun surreal(
            catalog: DefinitionCatalog,
            seed: Map<ResourceId, AuthoringRecord> = emptyMap(),
            graphLimits: GraphLimits = GraphLimits(),
            commitsKept: Int = COMMITS_KEPT,
        ): RealmFixture {
            val database = realmDatabase()
            val storage = SurrealAuthoringStorage(database).apply { storeSeed(seed) }
            return start(RealmFixture(database, catalog, storage, graphLimits = graphLimits, commitsKept = commitsKept))
        }

        private suspend fun start(fixture: RealmFixture): RealmFixture =
            fixture.also {
                try {
                    it.restart()
                } catch (failure: Throwable) {
                    it.close()
                    throw failure
                }
            }
    }
}

/** One saved relation row: its own id and the first and second resource it joins. */
data class StoredRelationRow(
    val row: String,
    val first: ResourceId,
    val second: ResourceId,
)
