package com.typewritermc.engine.stored

import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.BlobEndpoint
import com.typewritermc.services.libs.filetransfer.blob.BlobMetadata
import com.typewritermc.services.libs.filetransfer.blob.StoreResult
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import java.util.logging.Level
import java.util.logging.Logger
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds

/**
 * Puts the bytes of a [report] in the realm's artifact storage, however long that takes. Call it before the write that
 * names them takes its place in the order of submissions, so a slow upload holds up no other write. Nobody reads them
 * before that write is decided, and the storage drops them again some days later.
 */
@Suppress("TooGenericExceptionCaught") // Every failure to reach the storage is waited out.
internal suspend fun BlobEndpoint.keep(report: ByteArray) {
    val metadata = BlobMetadata(ArtifactDigest.sha256(report), report.size.toLong())
    var pause = 1.seconds
    while (true) {
        val result =
            try {
                store(metadata, report)
            } catch (failure: Exception) {
                currentCoroutineContext().ensureActive()
                log.log(Level.WARNING, "The realm could not keep a report of ${report.size} bytes. The next try is in $pause.", failure)
                null
            }
        when (result) {
            is StoreResult.Stored -> return
            is StoreResult.Invalid -> throw CaptureRefused("The realm did not keep the report: ${result.reason}")
            null -> Unit
        }
        @Suppress("ForbiddenMethodCall/engineWaits")
        delay(pause)
        pause = (pause * 2).coerceAtMost(1.minutes)
    }
}

private val log: Logger = Logger.getLogger("com.typewritermc.engine.stored.KeptReports")
