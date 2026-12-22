package com.typewritermc.engine.stored

import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.Local
import com.typewritermc.stored.Refused
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardCopyOption
import java.nio.file.StandardOpenOption
import java.time.Clock
import java.time.Instant
import java.util.UUID
import java.util.zip.CRC32

/** Stable across process loss. Sequence numbers are ordered within one engine lifetime. */
data class SubmissionId(
    val epoch: UUID,
    val sequence: Long,
)

/**
 * A write waiting for its decision, or for the committed rows to show it. [admitted] is when this engine took it, which
 * every prediction of it reads as the time, so a predicted moment does not move while the write waits. It is not kept on
 * disk: after a restart it is when the outbox opened.
 */
class QueuedSubmission internal constructor(
    val id: SubmissionId,
    payload: ByteArray,
    val decision: Decision?,
    val admitted: Instant,
    internal val dispatchReady: Boolean = true,
) {
    private val bytes = payload.copyOf()
    val payload: ByteArray get() = bytes.copyOf()
    internal val byteSize: Int get() = bytes.size
}

data class AdmittedWrite(
    val id: SubmissionId,
    val attempt: Local,
)

/**
 * Synced admission and decision recovery for portable writes. A decided write remains available for prediction
 * until the committed stream covers it. Owners must close the outbox before reopening the same file.
 */
class DurableOutbox(
    private val file: Path,
    private val capacity: Int,
    private val byteCapacity: Int = 16 * 1024 * 1024,
    private val admitted: (QueuedSubmission) -> Unit = {},
    private val decided: (SubmissionId) -> Unit = {},
    private val clock: Clock = Clock.systemUTC(),
) : AutoCloseable {
    private val directory = file.toAbsolutePath().parent
    private val lockChannel: FileChannel
    private val lock: java.nio.channels.FileLock
    private var epoch = UUID.randomUUID()
    val engineEpoch: UUID get() = synchronized(this) { epoch }

    private var next = 1L
    val admittedThrough: Long get() = synchronized(this) { next - 1 }
    private var covered = 0L
    private var entries = linkedMapOf<Long, QueuedSubmission>()
    private val outcomes = mutableMapOf<Long, CompletableDeferred<Decision>>()
    private var space = CompletableDeferred<Unit>()
    private var closed = false
    private var failed = false

    init {
        require(capacity > 0 && byteCapacity > 0)
        Files.createDirectories(directory)
        lockChannel = FileChannel.open(file.resolveSibling("${file.fileName}.lock"), StandardOpenOption.CREATE, StandardOpenOption.WRITE)
        try {
            lock = checkNotNull(lockChannel.tryLock()) { "The stored outbox is already open" }
            if (Files.exists(file)) restore() else persist(entries, next)
            entries.values.filter { it.decision == null }.forEach(admitted)
        } catch (
            @Suppress("TooGenericExceptionCaught") failure: Throwable,
        ) {
            lockChannel.close()
            throw failure
        }
    }

    suspend fun admit(
        payload: ByteArray,
        onlyWhenNoPending: Boolean = false,
        stillWanted: () -> Boolean = { true },
    ): AdmittedWrite {
        require(payload.size <= byteCapacity) { "The submission exceeds the outbox byte capacity" }
        val immutablePayload = payload.copyOf()
        while (true) {
            currentCoroutineContext().ensureActive()
            val wait =
                synchronized(this) {
                    available()
                    if (!stillWanted()) throw AdmissionWithdrawn()
                    if (onlyWhenNoPending && entries.values.any { it.decision == null }) throw PendingBeforeDispatch()
                    if (entries.size < capacity && entries.values.sumOf { it.byteSize.toLong() } + immutablePayload.size <= byteCapacity) {
                        check(next < Long.MAX_VALUE) { "The submission sequence is exhausted" }
                        val id = SubmissionId(epoch, next)
                        val now = clock.instant()
                        val staged = LinkedHashMap(entries)
                        staged[next] = QueuedSubmission(id, immutablePayload, null, now, dispatchReady = !onlyWhenNoPending)
                        persist(staged, next + 1)
                        if (!stillWanted()) {
                            persist(entries, next)
                            throw AdmissionWithdrawn()
                        }
                        if (onlyWhenNoPending) {
                            staged[next] = QueuedSubmission(id, immutablePayload, null, now)
                            persist(staged, next + 1)
                        }
                        admitted(staged.getValue(next))
                        entries = staged
                        next++
                        val result = CompletableDeferred<Decision>()
                        outcomes[id.sequence] = result
                        return AdmittedWrite(id, Local(result))
                    }
                    space
                }
            wait.await()
        }
    }

    /** Requests with a missing decision must be replayed with their original id. */
    @Synchronized fun pending(): List<QueuedSubmission> {
        available()
        return entries.values.filter { it.decision == null }
    }

    /** Evaluate these operations in order over the current committed snapshot. */
    @Synchronized fun predictions(): List<QueuedSubmission> {
        available()
        return entries.values.filter { it.id.sequence > covered && it.decision !is Refused }
    }

    @Synchronized fun decide(
        id: SubmissionId,
        decision: Decision,
    ) {
        available()
        require(id.epoch == epoch) { "The decision belongs to another engine lifetime" }
        val previous = entries[id.sequence] ?: return
        check(previous.decision == null || previous.decision == decision) { "The realm changed a recorded decision" }
        val staged = LinkedHashMap(entries)
        if (id.sequence <= covered || decision is Refused) {
            staged.remove(id.sequence)
        } else {
            staged[id.sequence] = QueuedSubmission(id, previous.payload, decision, previous.admitted)
        }
        persist(staged, next)
        entries = staged
        decided(id)
        outcomes.remove(id.sequence)?.complete(decision)
        signalSpace()
    }

    /** The realm supplies only its contiguous decided prefix, never the largest observed id. */
    @Synchronized fun cover(through: Long) {
        available()
        require(through >= 0 && through < next) { "The stream covers an unknown submission" }
        if (through <= covered) return
        val staged = LinkedHashMap(entries.filterValues { it.id.sequence > through || it.decision == null })
        persist(staged, next)
        entries = staged
        covered = through
        signalSpace()
    }

    /** Rechecks admission after the lifetime of a waiting caller changes. */
    @Synchronized internal fun reconsider() = signalSpace()

    private fun signalSpace() {
        val previous = space
        space = CompletableDeferred()
        previous.complete(Unit)
    }

    private fun available() {
        check(!closed) { "The stored outbox is closed" }
        check(!failed) { "The stored outbox must be reopened after a persistence failure" }
    }

    private fun persist(
        staged: Map<Long, QueuedSubmission>,
        following: Long,
    ) {
        try {
            val bytes =
                ByteArrayOutputStream()
                    .also { buffer ->
                        DataOutputStream(buffer).use { output ->
                            output.writeInt(0x54574f42)
                            output.writeLong(epoch.mostSignificantBits)
                            output.writeLong(epoch.leastSignificantBits)
                            output.writeLong(following)
                            output.writeInt(staged.size)
                            staged.values.forEach { entry -> writeEntry(output, entry) }
                        }
                    }.toByteArray()
            val temporary = file.resolveSibling("${file.fileName}.next")
            FileChannel
                .open(
                    temporary,
                    StandardOpenOption.CREATE,
                    StandardOpenOption.TRUNCATE_EXISTING,
                    StandardOpenOption.WRITE,
                ).use { channel ->
                    val body = ByteBuffer.wrap(bytes)
                    while (body.hasRemaining()) channel.write(body)
                    val checksum = ByteBuffer.allocate(8).putLong(CRC32().apply { update(bytes) }.value).flip()
                    while (checksum.hasRemaining()) channel.write(checksum)
                    channel.force(true)
                }
            Files.move(temporary, file, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
            FileChannel.open(directory, StandardOpenOption.READ).use { it.force(true) }
        } catch (
            @Suppress("TooGenericExceptionCaught") failure: Exception,
        ) {
            failed = true
            throw failure
        }
    }

    private fun writeEntry(
        output: DataOutputStream,
        entry: QueuedSubmission,
    ) {
        output.writeLong(entry.id.sequence)
        output.writeBoolean(entry.dispatchReady)
        val payload = entry.payload
        output.writeInt(payload.size)
        output.write(payload)
        check(entry.decision !is Refused) { "Refused submissions are never retained" }
        output.writeByte(if (entry.decision == null) 0 else 1)
    }

    private fun restore() {
        val bytes = Files.readAllBytes(file)
        if (bytes.size < 40) throw IOException("The stored outbox is truncated")
        val bodySize = bytes.size - 8
        val checksum = ByteBuffer.wrap(bytes, bodySize, 8).long
        if (CRC32().apply { update(bytes, 0, bodySize) }.value != checksum) throw IOException("The stored outbox checksum does not match")
        DataInputStream(ByteArrayInputStream(bytes, 0, bodySize)).use { input ->
            check(input.readInt() == 0x54574f42) { "Invalid stored outbox header" }
            epoch = UUID(input.readLong(), input.readLong())
            next = input.readLong()
            check(next > 0)
            val count = input.readInt()
            check(count >= 0 && count <= bodySize / 13)
            repeat(count) {
                val entry = readEntry(input)
                entries[entry.id.sequence] = entry
            }
            check(input.available() == 0) { "Unexpected stored outbox data" }
        }
        recoverUnfinishedAdmission()
    }

    private fun readEntry(input: DataInputStream): QueuedSubmission {
        val sequence = input.readLong()
        check(sequence in 1 until next && sequence !in entries)
        val dispatchReady = input.readBoolean()
        val size = input.readInt()
        check(size >= 0 && size <= input.available())
        val payload = ByteArray(size).also(input::readFully)
        val decision =
            when (input.readByte().toInt()) {
                0 -> null
                1 -> Committed
                else -> throw IOException("Invalid stored outbox decision")
            }
        return QueuedSubmission(SubmissionId(epoch, sequence), payload, decision, clock.instant(), dispatchReady)
    }

    private fun recoverUnfinishedAdmission() {
        val unfinished = entries.values.filterNot { it.dispatchReady }
        if (unfinished.isNotEmpty()) {
            val staged = unfinished.single()
            check(staged.id.sequence == next - 1 && staged.decision == null)
            entries.remove(staged.id.sequence)
            next--
            persist(entries, next)
        }
    }

    @Synchronized override fun close() {
        if (closed) return
        closed = true
        signalSpace()
        outcomes.values.forEach { it.completeExceptionally(IOException("The stored outbox was closed before a decision was recovered")) }
        outcomes.clear()
        lock.release()
        lockChannel.close()
    }
}

internal class AdmissionWithdrawn : Exception("The chain ended before dispatch")

internal class PendingBeforeDispatch : Exception()
