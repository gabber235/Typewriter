package com.typewritermc.engine.evidence

import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.Write

/** Hands the writes of one rule to [writes] and tells [record] what was decided, without waiting for it. */
internal class ObservedSubmissions(
    private val writes: Submissions,
    private val record: (EvidenceStep, String?) -> Unit,
) : Submissions {
    override suspend fun submit(write: Write): Attempt {
        val attempt = writes.submit(write)
        record(EvidenceStep.Submitted, null)
        attempt.onDecided(::decided)
        return attempt
    }

    override suspend fun submit(write: GuardedWrite): Decision = writes.submit(write).also(::decided)

    /** Why a write was refused is a text for people, so only that it was is told. */
    private fun decided(decision: Decision) =
        when (decision) {
            Committed -> record(EvidenceStep.Committed, null)
            is Refused -> record(EvidenceStep.Refused, null)
        }
}
