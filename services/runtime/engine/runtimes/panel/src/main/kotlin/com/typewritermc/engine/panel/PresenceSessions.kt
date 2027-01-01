package com.typewritermc.engine.panel

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.session.SessionTimings
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.identity.SessionSet
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.protocol.transport.OrganizationActorRouteScope
import com.typewritermc.protocol.transport.everyMemberOf
import com.typewritermc.protocol.transport.generated.organizationPresence
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import skirout.kernel.v1.record_id.RecordId
import skirout.kernel.v1.record_id.RecordIdKey
import skirout.kernel.v1.session_id.SessionId as WireSessionId
import skirout.organization.v1.presence.PresenceEvent
import skirout.organization.v1.presence.PresenceLocation
import java.time.Clock
import java.time.Instant
import kotlin.time.ComparableTimeMark
import kotlin.time.TimeSource

/**
 * The panel tabs in this engine's Realm, each a session of the tab's user, from the panel's presence heartbeat; there
 * is no second heartbeat. The first heartbeat in the Realm adds the tab's session, connected at that instant, and each
 * later one moves its deadline a key's time to live ahead. A tab that leaves the Realm or says it left is removed at once, and a tab whose
 * deadline passes is removed then, so its session ends after the vacancy. The protagonist is the user the broker bound
 * into the subject, never a value from the payload.
 *
 * Only the heartbeat rule changes the set: the [SessionSet] behind it stays private, so nothing else can connect, leave
 * or replace a tab's session.
 *
 * Deadlines are kept here, not by the messaging session presence arrives through: one expiry loop in [deployment], the
 * engine's own lifetime, removes every tab past its deadline, so a messaging session the host replaces changes nothing
 * about when a tab leaves, and the loop ends with the deployment.
 */
class PresenceSessions private constructor(
    private val realmId: String,
    private val timings: SessionTimings,
    deployment: CoroutineScope,
    private val time: TimeSource.WithComparableMarks,
    private val clock: Clock,
    private val set: SessionSet,
) : OnlineSessions by set {
    constructor(
        realmId: String,
        timings: SessionTimings,
        deployment: CoroutineScope,
        time: TimeSource.WithComparableMarks = TimeSource.Monotonic,
        clock: Clock = Clock.systemUTC(),
    ) : this(realmId, timings, deployment, time, clock, SessionSet())

    /** The open tabs, each with its deadline; changed only under its own lock, together with the set. */
    private val tabs = HashMap<SessionId, Tab>()

    /** Wakes the expiry loop when a tab opens while none was open. */
    private val opened = Channel<Unit>(Channel.CONFLATED)

    // Every deadline is set a time to live after its heartbeat, so a new one is never earlier than the one the loop waits
    // for: a tab whose deadline moved is found unexpired and the loop waits for the next earliest.
    init {
        deployment.launch {
            while (true) {
                val next = synchronized(tabs) { tabs.values.minOfOrNull { it.deadline } }
                if (next == null) {
                    opened.receive()
                } else {
                    // A heartbeat deadline on the wall clock: a silent tab ends the session.
                    @Suppress("ForbiddenMethodCall/engineWaits")
                    delay(next - time.markNow())
                    expire()
                }
            }
        }
    }

    /** Receives the presence of every member of [messaging]'s organization until cancelled. */
    suspend fun serve(messaging: HostedMessagingSession): Unit =
        coroutineScope {
            val presence =
                OrganizationActorRouteScope(
                    messaging.organizationId,
                    ANY_MEMBER,
                ).organizationPresence.everyMemberOf(messaging.organizationId)
            val router =
                messaging.communicator.createRouter(
                    communicatorRoutes { event(presence) { call -> receive(call.address.userId, call.event) } },
                    this,
                )
            val started = router.start()
            check(started == RouterResult.Success) { "The presence router could not start: $started" }
            try {
                awaitCancellation()
            } finally {
                withContext(NonCancellable) { router.stop() }
            }
        }

    private fun receive(
        userId: String,
        event: PresenceEvent,
    ) {
        when (event) {
            is PresenceEvent.ActiveWrapper -> {
                val tab = SessionId(event.value.sessionId)
                if (event.value.location.isIn(
                        realmId,
                    )
                ) {
                    heartbeat(tab.sessionOf(userId))
                } else {
                    end(tab)
                }
            }

            is PresenceEvent.LeftWrapper -> {
                end(SessionId(event.value.sessionId))
            }

            else -> {
                Unit
            }
        }
    }

    private fun heartbeat(session: Session) {
        synchronized(tabs) {
            tabs[session.id] = Tab(session, tabs[session.id]?.connected ?: clock.instant(), time.markNow() + timings.lease.ttl)
            publish()
        }
        opened.trySend(Unit)
    }

    private fun end(tab: SessionId) {
        synchronized(tabs) {
            if (tabs.remove(tab) != null) publish()
        }
    }

    private fun expire() {
        synchronized(tabs) {
            if (tabs.values.removeAll { it.deadline.hasPassedNow() }) publish()
        }
    }

    private fun publish() = set.replace(tabs.values.associate { it.session to it.connected })

    private class Tab(
        val session: Session,
        val connected: Instant,
        val deadline: ComparableTimeMark,
    )

    private companion object {
        /** The member of an organization actor scope whose value a subscription to every member leaves open. */
        const val ANY_MEMBER = "member"
    }
}

/** The session of this panel tab, for the user the broker bound as [user]. */
internal fun SessionId.sessionOf(user: String) = Session(Protagonist(PrincipalId(PrincipalId.USER, user)), this)

/** The session of the tab a request names, for its [user]. Null for a blank id, which is no session at all. */
internal fun WireSessionId.sessionOf(user: String): Session? = value.takeIf(String::isNotBlank)?.let { SessionId(it).sessionOf(user) }

/** Whether a panel tab at this location is in Realm [realmId]: on the Realm itself or on one of its resources. */
private fun PresenceLocation.isIn(realmId: String): Boolean =
    when (this) {
        is PresenceLocation.RealmWrapper -> value.realmId.isRealm(realmId)
        is PresenceLocation.ResourceWrapper -> value.realmId.isRealm(realmId)
        else -> false
    }

private fun RecordId.isRealm(realmId: String): Boolean = (key as? RecordIdKey.StringWrapper)?.value == realmId

/** Serves [presence] through every messaging session the host lends this engine, one at a time. */
class PresenceSessionsRegistrar(
    private val host: HostedRuntimeHost,
    private val presence: PresenceSessions,
) : RuntimeRegistrar {
    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.coroutineScope.launch { host.messaging.collectLatest { messaging -> messaging?.let { presence.serve(it) } } }
    }
}
