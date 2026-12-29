package com.typewritermc.engine.delivery.testing

import com.typewritermc.services.libs.communicator.transfer.TransportLimits
import com.typewritermc.services.libs.communicator.transport.InboundMessage
import com.typewritermc.services.libs.communicator.transport.MessageTransport
import com.typewritermc.services.libs.communicator.transport.OutboundMessage
import com.typewritermc.services.libs.communicator.transport.TransportError
import com.typewritermc.services.libs.communicator.transport.TransportResult
import java.util.concurrent.atomic.AtomicInteger
import kotlin.time.Duration

/**
 * Carries every request, and loses the reply to the first [lost]: the server took the request and answered, [then] runs,
 * and the caller sees a timeout.
 */
class LostReply(
    private val transport: MessageTransport,
    private val lost: Int = 1,
    private val then: suspend () -> Unit = {},
) : MessageTransport by transport {
    private val requests = AtomicInteger()

    override suspend fun request(
        message: OutboundMessage,
        timeout: Duration,
        limits: TransportLimits?,
    ): TransportResult<InboundMessage> {
        val reply = transport.request(message, timeout, limits)
        // Nobody listened yet, so there is no reply to lose. The sender knows that nobody has it and sends it again.
        if (reply is TransportResult.Failure && reply.error is TransportError.NoResponders) return reply
        if (requests.getAndIncrement() >= lost) return reply
        check(reply is TransportResult.Success) { "The request whose reply is lost was not answered: $reply" }
        then()
        return TransportResult.Failure(TransportError.Timeout())
    }
}
