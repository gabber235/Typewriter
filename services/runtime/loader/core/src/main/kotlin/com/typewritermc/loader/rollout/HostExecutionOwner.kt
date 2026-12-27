package com.typewritermc.loader.rollout

import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.work.HostedConnection
import com.typewritermc.services.libs.registrar.ServiceId
import skirout.service.v1.rollout.ParticipantStatus

/** Identifies the backend service and monotonic assignment revision that produced an execution intent. */
data class ExecutionRevision(
    val serviceId: ServiceId,
    val value: Long,
)

/** A null revision selects standalone execution; a null assignment requests complete removal. */
data class DesiredHostExecution(
    val revision: ExecutionRevision?,
    val assignment: ArtifactHostAssignment?,
)

/** The id of the [service] that runs an engine, and the [name] creators know that service by. */
data class ListedEngine(
    val service: String,
    val name: String,
)

/** Every engine the topology lists for [realmId], by its id. A higher [revision] is a newer list of the same Realm. */
data class RealmEngines(
    val realmId: RealmId,
    val revision: Long,
    val engines: Map<String, ListedEngine>,
)

/** What the topology says about this host: what it should run, and for a Realm host the [engines] of its Realm. */
data class HostTopology(
    val execution: DesiredHostExecution,
    val engines: RealmEngines?,
) {
    /**
     * This message, received after [previous] in one session, without what an earlier message already replaced. The
     * backend sends one after each change, and two of them can arrive in the wrong order.
     */
    fun after(previous: HostTopology?): HostTopology {
        if (previous == null) return this
        val stale = (previous.execution.revision?.value ?: 0) > (execution.revision?.value ?: 0)
        val newest = if (stale) previous.execution else execution
        val hosted = newest.assignment?.takeIf { RuntimePlacement.REALM in it.roles }?.realmId
        val lists = listOfNotNull(engines, previous.engines).filter { it.realmId == hosted }
        return HostTopology(newest, lists.maxByOrNull { it.revision })
    }
}

/** Owns the local resources created for one non null host assignment. */
internal interface HostAssignmentRuntime {
    val assignment: ArtifactHostAssignment
    val status: ParticipantStatus?

    suspend fun replaceSession(connection: HostedConnection?)

    suspend fun close()
}

/** Snapshot reported after an assignment has been applied and its resources are ready to report. */
internal data class HostExecutionObservation(
    val revision: ExecutionRevision,
    val roles: Set<RuntimePlacement>,
    val status: ParticipantStatus?,
)

/**
 * Owns applied intent, held resources, and report delivery independently.
 * The caller serializes operations and supplies the newest intent on each retry. Failed cleanup retains ownership;
 * an empty first assignment still produces an observation. Transport failure never rolls back completed cleanup.
 */
internal class HostExecutionOwner(
    private val create: (ArtifactHostAssignment) -> HostAssignmentRuntime,
) {
    private var runtime: HostAssignmentRuntime? = null
    private var applied: DesiredHostExecution? = null
    private var closing = false
    private var delivered: Pair<HostExecutionObservation, Long>? = null

    /** Whether resources for the current assignment still exist, including after failed cleanup. */
    val hasRuntime: Boolean get() = runtime != null

    /** Returns true only after the desired assignment and its lifecycle transition completed successfully. */
    fun isApplied(desired: DesiredHostExecution): Boolean = applied == desired && !closing

    suspend fun apply(
        desired: DesiredHostExecution,
        connection: HostedConnection?,
    ) {
        if (isApplied(desired)) return
        applied = null
        delivered = null
        if (closing || runtime?.assignment != desired.assignment) {
            closing = true
            runtime?.close()
            runtime = null
            closing = false
        }
        if (runtime == null) runtime = desired.assignment?.let(create)
        runtime?.replaceSession(connection)
        applied = desired
    }

    suspend fun replaceSession(connection: HostedConnection?) {
        if (!closing) runtime?.replaceSession(connection)
    }

    fun needsReport(
        desired: DesiredHostExecution,
        sessionId: Long?,
    ): Boolean {
        if (!isApplied(desired) || sessionId == null) return false
        val revision = desired.revision ?: return false
        return delivered != (HostExecutionObservation(revision, desired.assignment?.roles.orEmpty(), runtime?.status) to sessionId)
    }

    suspend fun report(
        desired: DesiredHostExecution,
        sessionId: Long?,
        submit: suspend (HostExecutionObservation) -> Unit,
    ) {
        if (!isApplied(desired) || sessionId == null) return
        val revision = desired.revision ?: return
        val observation = HostExecutionObservation(revision, desired.assignment?.roles.orEmpty(), runtime?.status)
        val delivery = observation to sessionId
        if (delivery == delivered) return
        submit(observation)
        delivered = delivery
    }

    suspend fun close() {
        closing = true
        runtime?.close()
        runtime = null
        applied = null
        delivered = null
        closing = false
    }
}
