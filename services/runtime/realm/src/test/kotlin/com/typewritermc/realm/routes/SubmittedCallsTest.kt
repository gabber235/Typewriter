package com.typewritermc.realm.routes

import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.InMemoryBlobEndpoint
import com.typewritermc.stored.LARGEST_REPORT_BYTES
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import skirout.editor.v1.stored.KeptCall
import skirout.editor.v1.stored.SubmittedCall
import skirout.editor.v1.type_catalog.DataValue

private val SERVER = Engine(EngineId("server"))
private val CALL = DataValue.StringValueWrapper("every item of this server")
private val BYTES = DataValue.serializer.toBytes(CALL).toByteArray()
private val KEPT = KeptCall(digest = ArtifactDigest.sha256(BYTES).value, size = BYTES.size.toLong())

val SubmittedCallsTest by testSuite {
    test("a report the engine kept in the storage is the call it stands for") {
        val storage = InMemoryBlobEndpoint().apply { put(BYTES) }

        SubmittedCalls(storage).read(SubmittedCall.KeptWrapper(KEPT), SERVER) shouldBe ReadCall.Known(CALL)
        SubmittedCalls(InMemoryBlobEndpoint()).read(SubmittedCall.SentWrapper(CALL), null) shouldBe ReadCall.Known(CALL)
    }

    test("a report that is gone, not what was announced or not from a server is refused with its reason") {
        val storage = InMemoryBlobEndpoint().apply { put(BYTES) }

        suspend fun refused(
            kept: KeptCall,
            sender: Engine? = SERVER,
            from: InMemoryBlobEndpoint = storage,
        ) = SubmittedCalls(from).read(SubmittedCall.KeptWrapper(kept), sender)

        val cases =
            listOf(
                refused(KEPT, from = InMemoryBlobEndpoint()) to REPORT_GONE,
                refused(KEPT.copy(size = KEPT.size + 1)) to REPORT_DIFFERS,
                refused(KEPT.copy(digest = "none")) to REPORT_DIFFERS,
                refused(KEPT.copy(size = LARGEST_REPORT_BYTES + 1L)) to REPORT_TOO_LARGE,
                refused(KEPT, sender = null) to ONLY_REPORTS_ARE_KEPT,
            )
        cases.forEach { (read, reason) -> withClue(reason) { read shouldBe ReadCall.Unreadable(reason) } }
    }
}
