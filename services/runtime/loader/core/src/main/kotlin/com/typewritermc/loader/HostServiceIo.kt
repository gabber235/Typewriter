package com.typewritermc.loader

import com.typewritermc.loader.api.work.WorkItem
import com.typewritermc.loader.api.work.WorkKind
import com.typewritermc.loader.api.work.WorkSource
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.loader.work.HostWork
import com.typewritermc.loader.work.counted
import com.typewritermc.services.libs.http.core.HttpTransport
import com.typewritermc.services.libs.registrar.ServiceIo
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.plus

/** The subject of everything the host's service does: no player's, so it holds no player's ticks. */
internal val REGISTRAR = WorkSubject("service", "registrar")

/**
 * How the host's service reaches outside its process, everything counted as the host's own work in [work] for
 * [REGISTRAR], whatever coroutine runs it, the messaging client's own included: each whole exchange over [http], each
 * request of its own messaging, and each file operation. Its tasks count the same way on its scope ([serviceScope]).
 * Closing it closes [http].
 */
internal class HostServiceIo(
    work: HostWork,
    http: HttpTransport,
) : AutoCloseable {
    private val registrar = ForRegistrar(work.inFlight)
    private val http = http.counted(registrar)

    /** What the host hands its service to reach outside its process. */
    val service = ServiceIo(this.http, { it.counted(registrar) }, work.io + WorkSubjects(setOf(REGISTRAR)))

    override fun close() = http.close()

    /** [work] with every item it begins for [REGISTRAR], whatever subjects the calling coroutine carries. */
    private class ForRegistrar(
        private val work: WorkSource,
    ) : WorkSource {
        override fun begin(
            name: String,
            subjects: Set<WorkSubject>?,
            kind: WorkKind,
        ): WorkItem = work.begin(name, setOf(REGISTRAR), kind)
    }
}

/** [parent] as the scope the host's service runs on: every task it runs counts as the host's own work for [REGISTRAR]. */
internal fun HostWork.serviceScope(parent: CoroutineScope): CoroutineScope = scope(parent + WorkSubjects(setOf(REGISTRAR)), "registrar")
