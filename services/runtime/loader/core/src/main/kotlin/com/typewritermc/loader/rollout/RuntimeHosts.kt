package com.typewritermc.loader.rollout

import com.typewritermc.loader.api.EngineCoverage
import com.typewritermc.loader.api.GameServer
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.loader.api.artifact.PublicationBlobRetention
import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.RuntimeWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.loader.work.HostWork
import com.typewritermc.loader.work.HostedConnection
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** The host as the runtimes it stages see it: each runtime gets its own view, whose work counts as that runtime's. */
interface RuntimeHosts {
    /** The host's work in flight, every runtime's included, and how long a drain of it waits. */
    val work: HostWork

    /** The host as [runtime] sees it, until the view closes once the runtime closed. */
    fun open(runtime: WorkRuntime): RuntimeHost
}

/** The host one staged runtime sees: its tasks and outbound operations count in [work] as [runtime]'s. */
interface RuntimeHost :
    HostedRuntimeHost,
    AutoCloseable {
    val runtime: WorkRuntime
}

/**
 * The views of one assignment's host: each takes its own session from the current connection and its own
 * [sharedArtifacts], given its runtime's work and the host's [connection], so both count in [work] as its runtime's; it
 * follows every connection [follow] hands it until it closes. Every view sees the same [engineCoverage],
 * [attachedEngines] and [gameServers].
 */
@Suppress("LongParameterList") // What every view of one host shares.
internal class SessionRuntimeHosts(
    override val work: HostWork,
    private val sharedArtifacts: (WorkSource, StateFlow<HostedConnection?>) -> SharedArtifactAccess,
    private val openTelemetry: OpenTelemetry,
    private val publicationRetention: PublicationBlobRetention?,
    private val engineCoverage: StateFlow<EngineCoverage> = EngineCoverage.unknown,
    private val attachedEngines: StateFlow<Map<String, String>?> = MutableStateFlow(null),
    private val gameServers: StateFlow<Map<String, GameServer>?> = MutableStateFlow(null),
) : RuntimeHosts {
    // One lock orders follow against open and close, so no view keeps a session the host already replaced.
    private val lock = Any()
    private val views = mutableSetOf<View>()
    private val current = MutableStateFlow<HostedConnection?>(null)

    /** The connection the views follow now, or null while the host has none. */
    val connection: StateFlow<HostedConnection?> = current.asStateFlow()

    /** Every open view now takes its session from [connection], counted as its runtime's. */
    fun follow(connection: HostedConnection?) =
        synchronized(lock) {
            current.value = connection
            views.forEach { it.follow(connection) }
        }

    override fun open(runtime: WorkRuntime): RuntimeHost =
        synchronized(lock) {
            View(runtime).also { view ->
                view.follow(current.value)
                views += view
            }
        }

    private inner class View(
        override val runtime: WorkRuntime,
    ) : RuntimeHost {
        override val work: RuntimeWork = this@SessionRuntimeHosts.work.inFlight.of(runtime)
        private val session = MutableStateFlow<HostedMessagingSession?>(null)
        override val messaging: StateFlow<HostedMessagingSession?> = session.asStateFlow()
        override val sharedArtifacts: SharedArtifactAccess = this@SessionRuntimeHosts.sharedArtifacts(work, connection)
        override val openTelemetry: OpenTelemetry get() = this@SessionRuntimeHosts.openTelemetry
        override val publicationRetention get() = this@SessionRuntimeHosts.publicationRetention
        override val engineCoverage get() = this@SessionRuntimeHosts.engineCoverage
        override val attachedEngines get() = this@SessionRuntimeHosts.attachedEngines
        override val gameServers get() = this@SessionRuntimeHosts.gameServers

        fun follow(current: HostedConnection?) {
            session.value = current?.session(work)
        }

        override fun close() {
            synchronized(lock) { views -= this }
        }
    }
}

/**
 * How the runtimes and the host of an assignment in [realmId] reach the Realm's shared artifacts, given the work that
 * reaches them and the host's current connection: a Realm host reads the artifacts it stores itself, [stored] counting
 * each operation in that work; any other host reads the Realm over the connection, each whole operation one item of
 * that work.
 */
internal fun realmSharedArtifacts(
    realmId: String,
    realmHost: Boolean,
    stored: (realmId: String, work: WorkSource) -> SharedArtifactAccess,
): (WorkSource, StateFlow<HostedConnection?>) -> SharedArtifactAccess =
    if (realmHost) {
        { work, _ -> stored(realmId, work) }
    } else {
        { work, connections -> HostedConnection.sharedArtifacts(connections, realmId, work) }
    }
