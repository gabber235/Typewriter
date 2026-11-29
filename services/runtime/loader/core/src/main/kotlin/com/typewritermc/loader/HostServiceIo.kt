package com.typewritermc.loader

import com.typewritermc.loader.work.HostWork
import com.typewritermc.loader.work.counted
import com.typewritermc.services.libs.http.core.HttpTransport
import com.typewritermc.services.libs.registrar.ServiceIo

/**
 * How the host's service reaches outside its process, everything counted as the host's own work in [work]: each whole
 * exchange over [http], each request of its own messaging, and each file operation. Closing it closes [http].
 */
internal class HostServiceIo(
    work: HostWork,
    http: HttpTransport,
) : AutoCloseable {
    private val http = http.counted(work.inFlight)

    /** What the host hands its service to reach outside its process. */
    val service = ServiceIo(this.http, { it.counted(work.inFlight) }, work.io)

    override fun close() = http.close()
}
