package com.typewritermc.engine.stored

import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkItem
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Kept
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Write
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.typed_value.PortableValue
import java.io.IOException
import java.nio.file.Files

val DurableOutboxTest by testSuite {
    test("local continuation waits for the predicted view while the realm reply remains outstanding") {
        coroutineScope {
            val file = Files.createTempDirectory("stored-outbox").resolve("writes")
            DurableOutbox(file, 1).use { outbox ->
                val installed = CompletableDeferred<Unit>()
                val waiting = CompletableDeferred<Long>()
                val reply = CompletableDeferred<Unit>()
                val sender =
                    EngineSubmissions(
                        this,
                        outbox,
                        object : StoredCallCodec {
                            override suspend fun encode(write: Write) = EncodedStoredCall(byteArrayOf(1), false)

                            override suspend fun encode(write: GuardedWrite): EncodedStoredCall = error("unguarded call")
                        },
                        StoredCommitTransport { _, _ ->
                            reply.await()
                            Committed
                        },
                        changed = {},
                        io = Dispatchers.IO,
                        awaitVisible = { id ->
                            waiting.complete(id.sequence)
                            installed.await()
                        },
                    )
                try {
                    val submitted = async { sender.submit(Changes.NONE) }
                    waiting.await() shouldBe 1L
                    submitted.isCompleted shouldBe false
                    installed.complete(Unit)
                    val attempt = submitted.await()
                    outbox.pending().size shouldBe 1
                    reply.complete(Unit)
                    attempt.await() shouldBe Committed
                } finally {
                    sender.stop()
                }
            }
        }
    }

    test("changes whose maker waits for the realm come back with what they keep") {
        coroutineScope {
            val kept =
                Kept(
                    mapOf("gained" to PortableValue(actualType = ScalarKind.TEXT.use, payload = DataValue.StringValueWrapper("gold"))),
                )
            DurableOutbox(Files.createTempDirectory("stored-outbox").resolve("writes"), 1).use { outbox ->
                val codec =
                    object : StoredCallCodec {
                        override suspend fun encode(write: Write) = EncodedStoredCall(byteArrayOf(1), true)

                        override suspend fun encode(write: GuardedWrite) = EncodedStoredCall(byteArrayOf(2), true)
                    }
                val sender = EngineSubmissions(this, outbox, codec, { _, _ -> kept }, changed = {}, awaitVisible = {}, io = Dispatchers.IO)
                try {
                    sender.submit(Changes.NONE) shouldBe kept
                    kept.await() shouldBe Committed
                } finally {
                    sender.stop()
                }
            }
        }
    }

    test("a push before its reply covers prediction while retaining the recoverable submission") {
        val file = Files.createTempDirectory("stored-outbox").resolve("writes")
        DurableOutbox(file, capacity = 1).use { outbox ->
            val admitted = outbox.admit(byteArrayOf(3))
            outbox.predictions().map { it.payload.single() } shouldBe listOf(3.toByte())
            outbox.cover(admitted.id.sequence)
            outbox.predictions().isEmpty() shouldBe true
            outbox.pending().single().id shouldBe admitted.id
            outbox.decide(admitted.id, Committed)
            admitted.attempt.await() shouldBe Committed
            outbox.pending().isEmpty() shouldBe true
        }
    }

    test("reopening keeps the submission identity and payload until its decision is recovered") {
        val file = Files.createTempDirectory("stored-outbox").resolve("writes")
        val original = DurableOutbox(file, 2).use { it.admit(byteArrayOf(9, 2)).id }
        DurableOutbox(file, 2).use { recovered ->
            val replay = recovered.pending().single()
            replay.id shouldBe original
            replay.payload.toList() shouldBe listOf(9.toByte(), 2.toByte())
            recovered.decide(original, Committed)
            recovered.predictions().single().id shouldBe original
            recovered.cover(original.sequence)
            recovered.pending().isEmpty() shouldBe true
            val next = recovered.admit(byteArrayOf(1))
            next.id.epoch shouldBe original.epoch
            next.id.sequence shouldBe original.sequence + 1
        }
    }

    test("a recovered decision keeps prediction until a committed snapshot covers it") {
        val file = Files.createTempDirectory("stored-outbox").resolve("writes")
        val id =
            DurableOutbox(file, 1).use { outbox ->
                val write = outbox.admit(byteArrayOf(4))
                outbox.decide(write.id, Committed)
                write.id
            }
        DurableOutbox(file, 1).use { recovered ->
            recovered.pending().isEmpty() shouldBe true
            recovered.predictions().single().id shouldBe id
            recovered.cover(id.sequence)
            recovered.predictions().isEmpty() shouldBe true
        }
    }

    test("a damaged durable file refuses recovery instead of replaying altered data") {
        val file = Files.createTempDirectory("stored-outbox").resolve("writes")
        DurableOutbox(file, 1).use { it.admit(byteArrayOf(8)) }
        val bytes = Files.readAllBytes(file)
        bytes[25] = (bytes[25].toInt() xor 1).toByte()
        Files.write(file, bytes)
        shouldThrow<IOException> { DurableOutbox(file, 1) }.message shouldBe "The stored outbox checksum does not match"
    }

    test("a chain ending during synced staging leaves no guarded work for restart") {
        val file = Files.createTempDirectory("stored-outbox").resolve("writes")
        DurableOutbox(file, 1).use { outbox ->
            var checks = 0
            shouldThrow<AdmissionWithdrawn> {
                outbox.admit(byteArrayOf(8), onlyWhenNoPending = true, stillWanted = { ++checks == 1 })
            }
            outbox.pending().isEmpty() shouldBe true
        }
        DurableOutbox(file, 1).use { recovered ->
            recovered.pending().isEmpty() shouldBe true
            recovered.admit(byteArrayOf(4)).id.sequence shouldBe 1
        }
    }

    test("a crash before guarded dispatch admission cannot revive an unsent spend") {
        val file = Files.createTempDirectory("stored-outbox").resolve("writes")
        var staging = byteArrayOf()
        DurableOutbox(file, 1).use { outbox ->
            var checks = 0
            outbox.admit(byteArrayOf(8), onlyWhenNoPending = true, stillWanted = {
                if (++checks == 2) staging = Files.readAllBytes(file)
                true
            })
        }
        Files.write(file, staging)
        DurableOutbox(file, 1).use { recovered ->
            recovered.pending().isEmpty() shouldBe true
            recovered.admit(byteArrayOf(4)).id.sequence shouldBe 1
        }
    }

    test("admitted durable work keeps its subject busy until the decision is recovered") {
        val file = Files.createTempDirectory("stored-outbox").resolve("writes")
        val work = InFlightWork()
        val running = mutableMapOf<SubmissionId, WorkItem>()
        val subject = WorkSubject("minecraft", "player")
        DurableOutbox(file, 1, admitted = { entry ->
            running[entry.id] = work.begin("stored submit", setOf(subject))
        }, decided = { id -> running.remove(id)?.end() }).use { outbox ->
            val write = outbox.admit(byteArrayOf(4))
            work.items.single().subjects shouldBe setOf(subject)
            outbox.cover(write.id.sequence)
            work.count shouldBe 1
            outbox.decide(write.id, Committed)
            work.count shouldBe 0
        }
    }

    test("capacity waits for a decision and stream coverage and cancelling an observer keeps the write") {
        coroutineScope {
            val file = Files.createTempDirectory("stored-outbox").resolve("writes")
            DurableOutbox(file, 1).use { outbox ->
                val first = outbox.admit(byteArrayOf(1))
                val waiting = async(start = CoroutineStart.UNDISPATCHED) { outbox.admit(byteArrayOf(2)) }
                waiting.isCompleted shouldBe false
                val observer = async(start = CoroutineStart.UNDISPATCHED) { first.attempt.await() }
                observer.cancel()
                observer.join()
                outbox.decide(first.id, Committed)
                first.attempt.await() shouldBe Committed
                waiting.isCompleted shouldBe false
                outbox.cover(first.id.sequence)
                val second = waiting.await()
                outbox.decide(second.id, Refused("Insufficient coins"))
                second.attempt.await() shouldBe Refused("Insufficient coins")
                outbox.predictions().isEmpty() shouldBe true
            }
        }
    }
}
