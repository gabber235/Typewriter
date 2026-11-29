package com.typewritermc.services.libs.registrar

import com.typewritermc.services.libs.communicator.transport.MessageTransport
import com.typewritermc.services.libs.http.core.HttpTransport
import kotlin.coroutines.CoroutineContext

/**
 * How a service reaches outside its process, each part supplied by its caller so the caller can count or bound it.
 * [http] carries its HTTP exchanges and stays owned by the caller. [messaging] wraps the transport the service's own
 * requests and events go through; the communicators the service lends out stay unwrapped, for each borrower to wrap
 * in its own way. [files] runs its file operations.
 */
class ServiceIo(
    val http: HttpTransport,
    val messaging: (MessageTransport) -> MessageTransport,
    val files: CoroutineContext,
)
