package com.typewritermc.realm.routes

import com.typewritermc.identity.Engine
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.BlobEndpoint
import com.typewritermc.services.libs.filetransfer.blob.BlobResult
import com.typewritermc.services.libs.filetransfer.blob.DigestAlgorithm
import com.typewritermc.stored.LARGEST_REPORT_BYTES
import okio.ByteString.Companion.toByteString
import skirout.editor.v1.stored.KeptCall
import skirout.editor.v1.stored.SubmittedCall
import skirout.editor.v1.type_catalog.DataValue

/** What an engine asks to write, or why the realm can never tell. */
internal sealed interface ReadCall {
    data class Known(
        val call: DataValue,
    ) : ReadCall

    data class Unreadable(
        val reason: String,
    ) : ReadCall
}

/**
 * Reads what engines submit, also a report too large to travel in its submission, which the engine put in [storage]
 * before. It is read whole or not at all. A storage that does not answer throws, so the engine asks again.
 */
internal class SubmittedCalls(
    private val storage: BlobEndpoint,
) {
    /** The [call] of the server [sender], or of anyone else when that is null. */
    suspend fun read(
        call: SubmittedCall,
        sender: Engine?,
    ): ReadCall =
        when (call) {
            is SubmittedCall.SentWrapper -> ReadCall.Known(call.value)
            is SubmittedCall.KeptWrapper -> if (sender == null) ReadCall.Unreadable(ONLY_REPORTS_ARE_KEPT) else read(call.value)
            else -> error("Unknown submitted call")
        }

    private suspend fun read(kept: KeptCall): ReadCall {
        if (kept.size > LARGEST_REPORT_BYTES) return ReadCall.Unreadable(REPORT_TOO_LARGE)
        val digest = kept.digestOrNull() ?: return ReadCall.Unreadable(REPORT_DIFFERS)
        return when (val found = storage.fetch(digest)) {
            is BlobResult.Success -> {
                if (found.value.size.toLong() != kept.size) return ReadCall.Unreadable(REPORT_DIFFERS)
                ReadCall.Known(DataValue.serializer.fromBytes(found.value.toByteString()))
            }

            BlobResult.NotFound -> {
                ReadCall.Unreadable(REPORT_GONE)
            }

            is BlobResult.Invalid -> {
                ReadCall.Unreadable("$REPORT_DIFFERS: ${found.reason}")
            }
        }
    }

    private fun KeptCall.digestOrNull(): ArtifactDigest? {
        try {
            return ArtifactDigest(DigestAlgorithm.SHA_256, digest)
        } catch (_: IllegalArgumentException) {
            return null
        }
    }
}

internal const val REPORT_GONE = "The realm no longer has the bytes of this report"
internal const val REPORT_DIFFERS = "The bytes of this report are not the ones the server announced"
internal const val REPORT_TOO_LARGE = "The report is larger than the $LARGEST_REPORT_BYTES bytes one can have"
internal const val ONLY_REPORTS_ARE_KEPT = "Only the report of a server can travel apart from its submission"
