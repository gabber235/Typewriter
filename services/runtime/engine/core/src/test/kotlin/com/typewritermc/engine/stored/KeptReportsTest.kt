package com.typewritermc.engine.stored

import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.BlobEndpoint
import com.typewritermc.services.libs.filetransfer.blob.BlobMetadata
import com.typewritermc.services.libs.filetransfer.blob.InMemoryBlobEndpoint
import com.typewritermc.services.libs.filetransfer.blob.StoreResult
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import java.io.IOException

private val REPORT = "every item of this server".encodeToByteArray()

val KeptReportsTest by testSuite {
    test("a report waits for a storage that does not answer, and is there under its digest once it does") {
        runTest {
            val storage = InMemoryBlobEndpoint()
            var failures = 3
            val away =
                object : BlobEndpoint by storage {
                    override suspend fun store(
                        expected: BlobMetadata,
                        content: ByteArray,
                    ): StoreResult = if (failures-- > 0) throw IOException("The realm is away") else storage.store(expected, content)
                }

            away.keep(REPORT)

            storage.content(ArtifactDigest.sha256(REPORT)) shouldBe REPORT
            storage.stores shouldBe 1
        }
    }

    test("a report the storage rejects is refused with its reason instead of tried forever") {
        runTest {
            val full =
                object : BlobEndpoint by InMemoryBlobEndpoint() {
                    override suspend fun store(
                        expected: BlobMetadata,
                        content: ByteArray,
                    ): StoreResult = StoreResult.Invalid("The disk is full.")
                }

            shouldThrow<CaptureRefused> { full.keep(REPORT) }.message shouldBe "The realm did not keep the report: The disk is full."
        }
    }
}
