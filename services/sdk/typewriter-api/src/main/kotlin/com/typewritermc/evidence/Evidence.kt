package com.typewritermc.evidence

import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.ResourceId
import skirout.editor.v1.evidence.EvidenceCursor
import skirout.editor.v1.type_catalog.ValueLocation
import java.time.Instant

/** Who raised an occurrence, as the broker proved it to every engine it reached. */
sealed interface OccurrenceSource {
    /** An engine of the registered service [id]. */
    data class Service(
        val id: String,
    ) : OccurrenceSource

    /** The realm's host, for what a panel user asked for. */
    data object RealmHost : OccurrenceSource
}

/**
 * One occurrence of an event. An event sent to another engine keeps it there, so what both engines did with it joins by
 * this id and never by comparing clocks. Only the [source] is proven: [run], one run of the engine that raised it, and
 * [id] within it are its own word, so an id never joins one of another source.
 *
 * The id stays in the context of all that follows from the event, so what the event decides by chance comes out the same
 * for every rule that asks, on each engine it reaches, and anew for the next event.
 */
data class OccurrenceId(
    val source: OccurrenceSource,
    val run: String,
    val id: String,
)

/**
 * What the runtime was seen to do. A step with a rule is about that rule alone, one without is about the whole
 * occurrence: `Denied` with a rule is that rule's verdict and without one the outcome of all verdicts together.
 */
enum class EvidenceStep {
    /** A source or another engine handed the occurrence to this engine. */
    Received,

    /** A chain of this engine raised it, and it waits for its turn. */
    Queued,

    /** An equal start joined this one while it waited, so it has one cause more and still runs once. */
    Merged,

    /** It ran no rule at all. */
    Dropped,

    /** A rule or an entry did not run for it. */
    Skipped,
    Passed,
    Allowed,
    Denied,
    Changed,

    /** A rule gave no verdict in time, so its fallback counted. */
    TimedOut,
    Started,
    Finished,
    Failed,
    Cancelled,

    /** A stored write of the rule was handed in. Its decision follows. */
    Submitted,
    Committed,

    /** A stored write of the rule was refused, or with a reason, an entry was and the chain left it through its refusal. */
    Refused,

    /** It was sent to other engines. */
    Sent,

    /** Another engine, or nobody, answered what became of it. */
    Answered,
}

/**
 * One thing the runtime did, in the order this engine did it. It holds names and codes only: never a value of the event,
 * an input of a rule or the text of a reason or a failure. [reason] identifies a framework decision. A denial uses
 * [EvidenceReasons.OTHER] because even an extension's reason code may contain player input.
 */
data class EvidenceRecord(
    /** Counts up by one per record of the same lane and [EvidenceCursor.window], so a hole is a lost record. */
    val sequence: Long,
    val at: Instant,
    val occurrence: OccurrenceId,
    /** Every occurrence that led to this one as far as known then. A merged start has several. */
    val causes: Set<OccurrenceId>,
    /** How many causes were left out because there were too many. */
    val moreCauses: Int,
    /** The class of the event. */
    val event: String,
    val step: EvidenceStep,
    /** The entry the rule ran for, or the entry that was started. */
    val entry: ResourceId?,
    /** The class of the rule. */
    val rule: String?,
    val reason: String?,
    /** The other engine a sent occurrence went to. */
    val engine: EngineId?,
    val publication: String?,
    /** The link it is about, by where that link is stored. [entry] is what the link leads to. */
    val link: ValueLocation? = null,
    /**
     * The class of the value that changed, for an event that tells of one. Entering an audience adds a value and leaving
     * it removes one, and then [entry] is the audience.
     */
    val declaration: String? = null,
    /** What began the chain this is a step of. Null for what began one itself. */
    val root: ChainRoot? = null,
)

/** The [entry] a chain began at, and the [event] that came to it, by the names an [EvidenceRecord] has for them. */
data class ChainRoot(
    val entry: ResourceId,
    val event: String,
    val declaration: String? = null,
)

/** How often one thing happened and when it last did. It is counted whether or not anybody inspects. */
data class EvidenceCount(
    val event: String,
    val step: EvidenceStep,
    val entry: ResourceId?,
    val rule: String?,
    val reason: String?,
    val times: Long,
    val last: Instant,
    val link: ValueLocation? = null,
)

/** The codes the runtime itself gives as a reason. */
object EvidenceReasons {
    /** A private reason supplied by an extension. */
    const val OTHER: String = "other"

    /** The connection it was for is gone or was replaced. */
    const val DISCONNECTED: String = "disconnected"

    /** This engine holds nobody it is about. */
    const val UNHELD: String = "unheld"

    /** Another publication replaced the one it was for. */
    const val PUBLICATION_REPLACED: String = "publication_replaced"

    /** The book of the entry does not apply to the player. */
    const val BOOK_DOES_NOT_APPLY: String = "book_does_not_apply"

    /** The publication has no entry the rule could run for. */
    const val NO_ENTRY: String = "no_entry"

    /** The condition of the link to the entry was not met, so the chain did not go that way. */
    const val LINK_CONDITION_NOT_MET: String = "link_condition_not_met"

    /** A link left out a value the entry it leads to needs, or worked out none for it. */
    const val INPUT_NOT_FILLED_IN: String = "input_not_filled_in"

    /** The condition of the entry was not met, so it did not run and nothing behind it did. */
    const val CONDITION_NOT_MET: String = "condition_not_met"

    /** Something the entry or the link needs was dropped while the chain was on its way. */
    const val THING_DROPPED: String = "thing_dropped"

    /** What the chain stored did not reach the server the entry goes on in time. */
    const val DATA_BEHIND: String = "data_behind"

    /** The entry is not in the publication. */
    const val ENTRY_NOT_PUBLISHED: String = "entry_not_published"

    /** The rule needs something this engine does not have at all. */
    const val NOT_AVAILABLE_HERE: String = "not_available_here"

    /** Nobody the rule could run for is on this engine. */
    const val NOBODY_HERE: String = "nobody_here"

    /** Something the rule needs has no value now. */
    const val MISSING_INPUT: String = "missing_input"

    /** The rule needs to know who caused the event, and nobody did. */
    const val MISSING_ORIGIN: String = "missing_origin"

    /** A follow up of a verdict ran, not a rule of its own. */
    const val FOLLOW_UP: String = "follow_up"

    /** The entry refused its own action, so it made no changes. */
    const val ACTION_REFUSED: String = "action_refused"

    /** The changes of the entry were refused, after its action was done. */
    const val CHANGES_REFUSED: String = "changes_refused"
}

/** Whose evidence: a player's own, or what is about no player, which needs a permission of its own. */
sealed interface EvidenceLane {
    data class Player(
        val protagonist: Protagonist,
    ) : EvidenceLane

    data object Engine : EvidenceLane
}

/**
 * Evidence of one lane after a cursor, oldest first. What it does not name was not seen, which is no proof that it did
 * not happen: see [gap], and [counts] for what happened while nobody inspected.
 */
data class EvidencePage(
    val records: List<EvidenceRecord>,
    /** Where the next read goes on. */
    val next: EvidenceCursor,
    /** Whether records remain after [next] now. */
    val more: Boolean,
    val gap: EvidenceGap,
    val counts: List<EvidenceCount>,
    /** How many of the lane's counts were dropped because there were too many. */
    val forgottenCounts: Long,
    /** Recording ends then unless somebody reads again. */
    val expires: Instant,
    /** The engine run that recorded this page, distinct from the sender of a remote occurrence. */
    val recorder: String,
    /** The clock of that engine as it made this page, to tell the age of its records by. */
    val now: Instant,
)

/** What is missing between the cursor and the records of a page. */
sealed interface EvidenceGap {
    data object None : EvidenceGap

    /** This many records could not be retained. */
    data class Evicted(
        val records: Long,
    ) : EvidenceGap

    /** Recording stopped and began again since the cursor, or its engine restarted, so what happened between is unknown. */
    data object Restarted : EvidenceGap
}
