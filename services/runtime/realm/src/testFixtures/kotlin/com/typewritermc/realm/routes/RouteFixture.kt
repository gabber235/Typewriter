package com.typewritermc.realm.routes

import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.generated.authoringEditCommit
import com.typewritermc.services.libs.communicator.address.MessageAddress
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.contract.EventContract
import com.typewritermc.services.libs.communicator.contract.UnaryContract
import com.typewritermc.services.libs.communicator.contract.WatchContract
import com.typewritermc.services.libs.communicator.router.CommunicatorRouter
import com.typewritermc.services.libs.communicator.router.CommunicatorRoutes
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.testing.FakeMessageTransport
import com.typewritermc.services.libs.communicator.transport.InboundMessage
import com.typewritermc.services.libs.communicator.transport.Payload
import com.typewritermc.services.libs.communicator.transport.TransportDelivery
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import io.kotest.matchers.shouldBe
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.yield
import skirout.editor.v1.authoring.CommitPreparedEditRequest
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import kotlin.time.Duration.Companion.seconds

/** The member whose requests the fixture delivers unless a test names another. */
internal const val ROUTE_MEMBER = "member"

/** The session reply inbox prefix of the panel member whose requests the fixture delivers. */
internal val PANEL_REPLY_INBOX = panelInbox(ROUTE_MEMBER)

/** The session reply inbox prefix of a panel connection of [user]. */
private fun panelInbox(user: String) = "_INBOX.$user.0123456789abcdef0123456789abcdef"

internal class RouteFixture(
    routes: (RealmRouteScope, Communicator) -> CommunicatorRoutes,
) : AutoCloseable {
    val transport = FakeMessageTransport()
    private val telemetry = TelemetryTestHarness.create()
    private val communicator = Communicator(transport, telemetry.telemetry, ContextPropagators.noop())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    val address = RealmRouteScope(organizationId = "organization", realmId = "realm")
    private val router: CommunicatorRouter = communicator.createRouter(routes(address, communicator), scope)
    private var replySequence = 0

    init {
        runBlocking { router.start() shouldBe RouterResult.Success }
    }

    /** Sends [request] to the route of [contract] as the panel does and returns the decoded reply. */
    suspend fun <Request : Any, Response : Any> call(
        contract: RealmRouteScope.() -> UnaryContract<RealmRouteScope, Request, Response>,
        request: Request,
    ): Response =
        send(
            contract,
            address
                .contract()
                .request.codec
                .encode(request)
                .toByteArray(),
        )

    /** Sends the raw [payload] to the route of [contract], as a client with a broken encoder would, and decodes the reply. */
    suspend fun <Response : Any> send(
        contract: RealmRouteScope.() -> UnaryContract<RealmRouteScope, *, Response>,
        payload: ByteArray,
    ): Response {
        val unary = address.contract()
        return unary.replies.codec.decode(exchange(unary.request.address.render(address), payload))
    }

    /** Sends [request] to the commit route as the member [user] does. */
    suspend fun commit(
        request: CommitPreparedEditRequest,
        user: String = ROUTE_MEMBER,
    ): CommitPreparedEditResponse = sendCommit(encode(request), user)

    /** Sends the raw [payload] to the commit route as the member [user], as a client with a broken encoder would. */
    suspend fun sendCommit(
        payload: ByteArray,
        user: String = ROUTE_MEMBER,
    ): CommitPreparedEditResponse {
        val caller = RealmActorRouteScope(address.organizationId, address.realmId, user)
        val commit = caller.authoringEditCommit
        return commit.replies.codec.decode(exchange(commit.request.address.render(caller), payload, inbox = panelInbox(user)))
    }

    /** Sends [request] to the realm service route of [contract] as the service [service] does. */
    suspend fun <Request : Any, Response : Any> callAsService(
        service: String,
        contract: RealmServiceRouteScope.() -> UnaryContract<RealmServiceRouteScope, Request, Response>,
        request: Request,
    ): Response {
        val caller = RealmServiceRouteScope(address.organizationId, address.realmId, service)
        val unary = caller.contract()
        val payload =
            unary.request.codec
                .encode(request)
                .toByteArray()
        return unary.replies.codec.decode(exchange(unary.request.address.render(caller), payload, inbox = "_INBOX.$service"))
    }

    /** Sends [request] to [to] as [user], a member of the realm, and returns the decoded reply. */
    suspend fun <Address : Any, Request : Any, Response : Any> callAs(
        user: String,
        contract: UnaryContract<Address, Request, Response>,
        to: Address,
        request: Request,
    ): Response =
        contract.replies.codec.decode(
            exchange(
                contract.request.address.render(to),
                contract.request.codec
                    .encode(request)
                    .toByteArray(),
                inbox = panelInbox(user),
            ),
        )

    /** The updates of [contract] the routes published to [to] so far, in order. */
    fun <Address : Any, Update : Any> updates(
        contract: WatchContract<Address, *, *, Update>,
        to: Address,
    ): List<Update> {
        val address = contract.updates.address.render(to)
        return transport.publications.filter { it.address == address }.map { contract.updates.codec.decode(it.payload) }
    }

    /** Opens the watch of [contract] with [request] and returns the initial reply the route answers with. */
    suspend fun <Request : Any, Initial : Any> watch(
        contract: RealmRouteScope.() -> WatchContract<RealmRouteScope, Request, Initial, *>,
        request: Request,
    ): Initial {
        val watch = address.contract()
        return watch.initial.replies.codec.decode(
            exchange(
                watch.initial.request.address
                    .render(address),
                watch.initial.request.codec
                    .encode(request)
                    .toByteArray(),
            ),
        )
    }

    /** The events of [contract] the routes published so far, in order. */
    fun <Event : Any> events(contract: RealmRouteScope.() -> EventContract<RealmRouteScope, Event>): List<Event> {
        val event = address.contract()
        val to = event.address.render(address)
        return transport.actions
            .filterIsInstance<FakeMessageTransport.Action.Publish>()
            .filter { it.message.address == to }
            .map { event.codec.decode(it.message.payload) }
    }

    private suspend fun exchange(
        to: MessageAddress,
        payload: ByteArray,
        inbox: String = PANEL_REPLY_INBOX,
    ): Payload = transport.exchange(to, payload, replyTo = MessageAddress.of("$inbox.${replySequence++}"))

    override fun close() {
        runBlocking { router.stop() }
        scope.cancel()
        transport.close()
        telemetry.close()
    }
}
