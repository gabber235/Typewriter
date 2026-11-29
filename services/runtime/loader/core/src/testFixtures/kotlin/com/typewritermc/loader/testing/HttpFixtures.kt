package com.typewritermc.loader.testing

import com.typewritermc.services.libs.http.core.HttpHeaders
import com.typewritermc.services.libs.http.core.HttpMethod
import com.typewritermc.services.libs.http.core.HttpOperation
import com.typewritermc.services.libs.http.core.HttpRequest
import com.typewritermc.services.libs.http.core.HttpResponse
import com.typewritermc.services.libs.http.core.HttpResult
import com.typewritermc.services.libs.http.core.HttpTransport
import com.typewritermc.services.libs.telemetry.ErrorSlug
import java.net.URI

/** A registrar request to issue the service's identity. */
val IDENTITY_REQUEST =
    HttpRequest(
        HttpOperation("registrar.identity", ErrorSlug.of("registrar-http-failed")),
        HttpMethod.POST,
        URI("https://api.example.test/service/identity/issue"),
    )

/** An HTTP transport that answers every request with an empty 200 until it is closed, and refuses requests after. */
class ClosableHttpTransport :
    HttpTransport,
    AutoCloseable {
    @Volatile
    var closed = false
        private set

    override suspend fun execute(request: HttpRequest): HttpResult {
        check(!closed) { "The HTTP transport is closed." }
        return HttpResult.Success(HttpResponse(200, HttpHeaders.Empty, byteArrayOf()))
    }

    override fun close() {
        closed = true
    }
}
