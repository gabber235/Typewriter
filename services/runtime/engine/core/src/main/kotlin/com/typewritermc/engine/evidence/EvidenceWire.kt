package com.typewritermc.engine.evidence

import com.typewritermc.evidence.ChainRoot
import com.typewritermc.evidence.EvidenceCount
import com.typewritermc.evidence.EvidenceGap
import com.typewritermc.evidence.EvidenceLane
import com.typewritermc.evidence.EvidencePage
import com.typewritermc.evidence.EvidenceRecord
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.toSkir
import skirout.editor.v1.evidence.OccurrenceRef
import skirout.editor.v1.event.ChainRoot as WireRoot
import skirout.editor.v1.evidence.EvidenceCount as WireCount
import skirout.editor.v1.evidence.EvidenceGap as WireGap
import skirout.editor.v1.evidence.EvidenceLane as WireLane
import skirout.editor.v1.evidence.EvidencePage as WirePage
import skirout.editor.v1.evidence.EvidenceRecord as WireRecord
import skirout.editor.v1.evidence.EvidenceStep as WireStep
import skirout.editor.v1.evidence.OccurrenceSource as WireSource
import skirout.kernel.v1.principal_id.PrincipalId as WirePrincipalId
import skirout.kernel.v1.session_id.EngineId as WireEngineId

fun EvidencePage.toWire(): WirePage =
    WirePage(
        records = records.map { it.toWire() },
        next = next,
        recorder = recorder,
        more = more,
        gap = gap.toWire(),
        counts = counts.map { it.toWire() },
        forgottenCounts = forgottenCounts,
        expires = expires,
        now = now,
    )

fun EvidenceLane.toWire(): WireLane =
    when (this) {
        EvidenceLane.Engine -> {
            WireLane.ENGINE
        }

        is EvidenceLane.Player -> {
            WireLane.PlayerWrapper(WirePrincipalId(kind = protagonist.principal.kind, id = protagonist.principal.id))
        }
    }

/** Null for a lane this engine does not know or a player that cannot exist. */
fun WireLane.toLane(): EvidenceLane? =
    when (this) {
        WireLane.ENGINE -> EvidenceLane.Engine
        is WireLane.PlayerWrapper -> runCatching { EvidenceLane.Player(Protagonist(PrincipalId(value.kind, value.id))) }.getOrNull()
        else -> null
    }

private fun EvidenceRecord.toWire() =
    WireRecord(
        sequence = sequence,
        at = at,
        occurrence = occurrence.toWire(),
        causes = causes.map { it.toWire() },
        moreCauses = moreCauses,
        event = event,
        step = step.toWire(),
        entry = entry?.toSkir(),
        rule = rule,
        reason = reason,
        engine = engine?.let { WireEngineId(value = it.value) },
        publication = publication,
        link = link,
        declaration = declaration,
        root = root?.toWire(),
    )

internal fun ChainRoot.toWire() = WireRoot(entry = entry.toSkir(), event = event, declaration = declaration)

private fun EvidenceCount.toWire() =
    WireCount(
        event = event,
        step = step.toWire(),
        entry = entry?.toSkir(),
        rule = rule,
        reason = reason,
        link = link,
        times = times,
        last = last,
    )

private fun OccurrenceId.toWire() =
    OccurrenceRef(
        source =
            when (val source = source) {
                is OccurrenceSource.Service -> WireSource.ServiceWrapper(source.id)
                OccurrenceSource.RealmHost -> WireSource.REALM_HOST
            },
        run = run,
        id = id,
    )

private fun EvidenceGap.toWire(): WireGap =
    when (this) {
        EvidenceGap.None -> WireGap.NONE
        is EvidenceGap.Evicted -> WireGap.EvictedWrapper(records)
        EvidenceGap.Restarted -> WireGap.RESTARTED
    }

@Suppress("CyclomaticComplexMethod") // One line per step, and the compiler finds a missing one.
private fun EvidenceStep.toWire(): WireStep =
    when (this) {
        EvidenceStep.Received -> WireStep.RECEIVED
        EvidenceStep.Queued -> WireStep.QUEUED
        EvidenceStep.Merged -> WireStep.MERGED
        EvidenceStep.Dropped -> WireStep.DROPPED
        EvidenceStep.Skipped -> WireStep.SKIPPED
        EvidenceStep.Passed -> WireStep.PASSED
        EvidenceStep.Allowed -> WireStep.ALLOWED
        EvidenceStep.Denied -> WireStep.DENIED
        EvidenceStep.Changed -> WireStep.CHANGED
        EvidenceStep.TimedOut -> WireStep.TIMED_OUT
        EvidenceStep.Started -> WireStep.STARTED
        EvidenceStep.Finished -> WireStep.FINISHED
        EvidenceStep.Failed -> WireStep.FAILED
        EvidenceStep.Cancelled -> WireStep.CANCELLED
        EvidenceStep.Submitted -> WireStep.SUBMITTED
        EvidenceStep.Committed -> WireStep.COMMITTED
        EvidenceStep.Refused -> WireStep.REFUSED
        EvidenceStep.Sent -> WireStep.SENT
        EvidenceStep.Answered -> WireStep.ANSWERED
    }
