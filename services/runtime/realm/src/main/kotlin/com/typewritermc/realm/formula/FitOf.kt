package com.typewritermc.realm.formula

import com.typewritermc.authoring.Misfit
import com.typewritermc.authoring.MisfitCause
import com.typewritermc.authoring.edit.fitInOrder
import com.typewritermc.authoring.edit.isWithin
import com.typewritermc.authoring.edit.problemsInOrder
import com.typewritermc.authoring.of
import com.typewritermc.authoring.unavailableType
import com.typewritermc.formula.chain.USE_VALUES
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.realm.authoring.FaultyLinksOf
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.bookOf
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.catalog.DerivedFailure
import com.typewritermc.types.catalog.Unavailability
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.misfits
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Every misfit of [resource]'s record: a type that is gone or invalid, a value of the wrong shape, a link at a slot its
 * type lacks. It reads the whole record and the tracked catalog, so a declaration edit reruns it on every holder that
 * reached that declaration, and a holder fixing its own value reruns it too. A save refuses the new ones at what it
 * wrote, and [FitOf] shows them all, so the two never disagree.
 */
internal data class MisfitsOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<Misfit>> {
    context(reads: RealmReads)
    override fun compute(): List<Misfit> {
        val authored = tracked()
        val record = authored.record(resource) ?: return emptyList()
        return record.misfits(resource, authored.viewCatalog.checked) {
            reads
                .read(FaultyLinksOf(resource))
                .total.values
                .fitInOrder()
        }
    }
}

/**
 * The one reporter of fit, for every record, code or content: one finding per misfit worth showing, one per value its
 * Kotlin type refuses, and one per value that a game server lacks or cannot take. Each blocks publish, except a
 * value that some server never reported on, which only warns. The graph keeps a result for every resource, so they share one.
 */
internal data class FitOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val all = reads.read(MisfitsOf(resource))
        // One finding per gone or invalid type, at its outermost use. What sits at or under a use of it is its
        // consequence and is not shown; a misfit elsewhere still is.
        val uses = all.filter { it.cause is MisfitCause.TypeUnavailable }
        val causes = uses.groupBy { it.unavailableType }.values.map { group -> group.minBy { it.problem.location.path.segments.size } }
        val consequences = all.filter { misfit -> misfit !in uses && uses.any { misfit.problem.location.isWithin(it.problem.location) } }
        val shown = causes + (all - uses.toSet() - consequences.toSet() - filledInForNothing(all).toSet())
        val misfits =
            shown.distinct().map { misfit ->
                val related = uses.filter { misfit in causes && it.unavailableType == misfit.unavailableType && it != misfit }
                misfit.toFinding(related.map { it.problem.location })
            }
        val stored = storedValues(resource)
        return misfits + stored.refused + serverFindings(resource, stored.onServers)
    }

    /**
     * The values among [all] that this use gives to a book that runs by itself. Such a book asks for nothing, which
     * [UseFindings] already says at the use, so these are only its consequence. A value for something that is not in that
     * book has no field for another reason, and stays.
     */
    context(reads: RealmReads)
    private fun filledInForNothing(all: List<Misfit>): List<Misfit> {
        val given = all.mapNotNull { misfit -> misfit.givenTo()?.let { misfit to it } }.ifEmpty { return emptyList() }
        val book = bookRunningByItself(resource) ?: return emptyList()
        return given.filter { (_, part) -> bookOf(part) == book }.map { (misfit, _) -> misfit }
    }
}

/** The part of a used book that this gives a value to, when it is a whole such value without a field for it. */
private fun Misfit.givenTo(): ResourceId? {
    val path = problem.location.path
    if (cause != MisfitCause.Undeclared || path.segments.size != 2 || path.rootField() != USE_VALUES) return null
    return (path.segments.last() as? PathSegment.FieldWrapper)?.let { ResourceId(value = it.value.name) }
}

/**
 * The one reporter of broken links: one finding per link [resource] holds that the graph judged broken, wherever the
 * link is and whatever it points at, at the link itself. Each blocks publish.
 */
internal data class LinkProblemsOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> =
        reads
            .read(FaultyLinksOf(resource))
            .total.values
            .problemsInOrder()
            .map { ContentFinding(it.code, linkProblemMessage(it.code), it.location) }
}

/** What a creator reads about a broken link with problem [code]. */
private fun linkProblemMessage(code: String): String = LINK_PROBLEMS[code] ?: "This link is broken ($code)."

private val LINK_PROBLEMS =
    mapOf(
        "unknown_endpoint" to "This link is at an endpoint no relation declares.",
        "ambiguous_endpoint" to "This link is at an endpoint more than one relation declares.",
        "target_resource_missing" to "This link points at a resource that does not exist.",
        "source_resource_type_mismatch" to "The resource holding this link is not of a type its relation allows here.",
        "target_resource_type_mismatch" to "This link points at a resource of a type its relation does not allow.",
        "opposite_occurrence_mismatch" to "The other end of this link does not point back at it.",
        "inlet_missing" to "This link goes into an inlet that is no longer there.",
        "inlet_without_use" to "This link goes into an inlet, which only a use of its book has.",
        "inlet_of_another_book" to "This link goes into an inlet of another book than the one used here.",
        "inlet_leads_nowhere" to "This link goes into an inlet that leads to nothing.",
        "inlet_circle" to "This link goes into inlets that lead to each other, without end.",
    )

/** The finding a creator sees at the misfit; a use of an unavailable type says why that type is unavailable. */
private fun Misfit.toFinding(related: List<ValueLocation>): ContentFinding {
    val code = problem.code
    val location = problem.location
    val cause =
        cause as? MisfitCause.TypeUnavailable
            ?: return ContentFinding("value_mismatch", "This value does not fit its type ($code).", location)
    // A computed type that aliases another resource's names that resource, whose bind is the one to fix.
    val elsewhere = (cause.why as? Unavailability.Computed)?.at?.owner?.takeIf { it != cause.type.contentOwner() }
    return ContentFinding(code, cause.why.message(cause.type), location, related + listOfNotNull(elsewhere?.let { ValueLocation.of(it) }))
}

/** What a creator reads about a use of [type], which is unavailable for this reason. */
internal fun Unavailability.message(type: TypeDefinitionId): String =
    when (this) {
        Unavailability.Missing -> "A custom type used here no longer exists."
        Unavailability.AliasLoop -> "The custom type used here is defined by itself."
        is Unavailability.Invalid -> "The custom type used here is not valid ($code)."
        is Unavailability.Computed -> if (at.owner == type.contentOwner()) at.failure.message() else at.failure.aliasedMessage()
    }

/** What a creator reads about a computed type that leads nowhere; a failed bind gives its own words. */
private fun DerivedFailure.message(): String =
    when (this) {
        DerivedFailure.NoBlock -> "No bind computes the type used here."
        is DerivedFailure.Conflict -> "More than one bind computes the type used here, so none decides it."
        is DerivedFailure.Loop -> "The type used here is computed from itself."
        is DerivedFailure.Failed -> "The type used here could not be computed: $message"
    }

/** What a creator reads about a computed type that follows another resource's computed type, which leads nowhere. */
private fun DerivedFailure.aliasedMessage(): String =
    "The type used here follows another resource's computed type, which " +
        when (this) {
            DerivedFailure.NoBlock -> "no bind computes."
            is DerivedFailure.Conflict -> "more than one bind computes, so none decides it."
            is DerivedFailure.Loop -> "is computed from itself."
            is DerivedFailure.Failed -> "could not be computed: $message"
        }
