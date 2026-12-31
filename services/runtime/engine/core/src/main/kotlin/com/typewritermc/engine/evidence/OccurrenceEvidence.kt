package com.typewritermc.engine.evidence

import com.typewritermc.events.Delivered
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.SendResult
import com.typewritermc.evidence.ChainRoot
import com.typewritermc.evidence.EvidenceReasons
import com.typewritermc.evidence.EvidenceStep
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.ValueLocation

/** What an occurrence is called in the evidence: its event class, the entry it starts or is about, and the publication it is for. */
internal data class OccurrenceName(
    val event: String,
    val entry: ResourceId? = null,
    val publication: String? = null,
    /** The class of the value the event says has changed. */
    val declaration: String? = null,
    /** What began the chain, for a step of one. */
    val root: ChainRoot? = null,
    /** Set for what following the evidence raises itself, which would otherwise never end. */
    val silent: Boolean = false,
)

/** Where the runtime tells what it does with one occurrence, [about] whom it is. */
class OccurrenceEvidence internal constructor(
    private val evidence: EngineEvidence,
    val id: OccurrenceId,
    private val about: Identity?,
    internal val what: OccurrenceName,
    /** Only the owner of the parked chain appends causes. Readers see an immutable snapshot. */
    @Volatile internal var causes: Causes,
) {
    /**
     * Records that [step] happened, for [rule] when it is about one, which ran for [entry] and [subject]. Only framework
     * reasons belong here. A denial may contain event data even in its code.
     */
    @Suppress("LongParameterList") // Each is one independent fact of one record.
    internal fun record(
        step: EvidenceStep,
        reason: String? = null,
        rule: HandlerPlan<*>? = null,
        entry: ResourceId? = what.entry,
        subject: Identity? = about,
        engine: EngineId? = null,
        link: ValueLocation? = null,
    ) {
        if (what.silent) return
        val publicReason = if (step == EvidenceStep.Denied) EvidenceReasons.OTHER else reason
        evidence.add(
            subject.lane,
            Observed(what.event, step, entry, rule?.let { it::class.java.name }, publicReason, engine, link),
            this,
        )
    }

    /** Queueing and execution can see different publications for the very same occurrence. */
    internal fun applied(publication: String?): OccurrenceEvidence =
        if (what.publication == publication) this else evidence.occurrence(id, about, what.copy(publication = publication), causes)

    /** [other] is an equal start that will not run on its own. */
    internal fun joinedBy(other: OccurrenceEvidence) {
        causes = causes.and(other.causes, evidence.limits.causes)
        record(EvidenceStep.Merged)
    }

    /** What something raised by this occurrence names as its cause. */
    internal fun asCause(): Causes = if (what.silent) Causes.NONE else Causes(setOf(id))

    /** What became of the occurrence on the engines it was sent to. */
    internal fun answered(result: SendResult) =
        when (result) {
            is SendResult.Answered -> {
                result.outcomes.forEach { (to, outcome) ->
                    record(EvidenceStep.Answered, outcome.code, engine = to.engine)
                }
            }

            SendResult.NotHandled -> {
                record(EvidenceStep.Answered, "not_held")
            }

            is SendResult.Ambiguous -> {
                record(EvidenceStep.Answered, "ambiguous")
            }

            is SendResult.Refused -> {
                record(EvidenceStep.Answered, "refused")
            }
        }
}

private val Delivered.code: String
    get() =
        when (this) {
            Delivered.Done -> "done"
            is Delivered.Filled -> "filled"
            is Delivered.Unavailable -> "unavailable"
            is Delivered.Denied -> "denied"
            Delivered.NotHandled -> "not_handled"
            is Delivered.Failed -> "failed"
            Delivered.Unknown -> "unknown"
        }
