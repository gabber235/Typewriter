package com.typewritermc.realm.checking

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.checking.reason
import com.typewritermc.formula.values.ValueShape
import com.typewritermc.realm.authoring.CapturedAuthoringReads
import com.typewritermc.realm.authoring.ViewReadHealth
import com.typewritermc.realm.catalog.CheckPlan
import com.typewritermc.realm.catalog.ExtensionCatalog
import com.typewritermc.realm.formula.REALM_SUBJECT
import skirout.editor.v1.checking.CheckInstanceId
import skirout.editor.v1.checking.CheckOutcome
import skirout.editor.v1.type_catalog.RuleId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The subjects every plan of these extensions finds at the authored node [at], whose own row is [shape], and the health
 * of each plan whose discovery there did not finish. A resource root finds the subjects of the whole resource (each,
 * content, and a root that represents a plan's owner); any other node finds the occurrences it holds through its own
 * nominal type, so adding an item discovers only that item's nodes. Each plan reads the view only through a reader
 * [newReads] gives it, so its reads and its health are its own. [holdsContent] says whether the resource has something
 * for the content rule to report. Realm wide plans find nothing here; [realmSubjects] gives theirs.
 */
internal fun ExtensionCatalog.discoverSubjectsAt(
    at: ValueLocation,
    shape: ValueShape,
    newReads: () -> CapturedAuthoringReads,
    holdsContent: () -> Boolean,
): Discovered {
    val subjects = mutableListOf<CheckSubject>()
    val unfinished = linkedMapOf<RuleId, ViewReadHealth>()
    plans.forEach { plan ->
        val reads = newReads()
        subjects += reads.subjectsOf(plan, at, shape, holdsContent)
        val health = reads.health()
        if (health.outcome(plan.rule.origin, CheckRunDiagnostics.of(plan.rule, "discovery")) != CheckOutcome.FINISHED) {
            unfinished[plan.rule] = health
        }
    }
    return Discovered(subjects, unfinished)
}

/** The subjects [plan] finds at the authored node [at], whose own row is [shape], read through these reads. */
private fun CapturedAuthoringReads.subjectsOf(
    plan: CheckPlan,
    at: ValueLocation,
    shape: ValueShape,
    holdsContent: () -> Boolean,
): List<CheckSubject> {
    val root = at.path.segments.isEmpty()
    return when (plan) {
        is CheckPlan.Simple -> {
            occurrencesAt(plan.owned.recipe.owner.owner, at, shape).map { binding -> plan.subject(binding.location) }
        }

        is CheckPlan.Portable -> {
            occurrencesAt(plan.recipe.origin.owner, at, shape).flatMap { binding ->
                if (!matchesRepresentation(binding, plan.recipe.relativePath, plan.recipe.representationCondition)) {
                    emptyList()
                } else {
                    expand(binding.location, plan.recipe.relativePath).map { location -> plan.subject(location, binding.location) }
                }
            } + contributionSubjects(plan, at, shape)
        }

        is CheckPlan.Each<*> -> {
            if (root) listOfNotNull(discoverResource(plan.type, at.resource)?.let { plan.subject(it.location) }) else emptyList()
        }

        is CheckPlan.Content -> {
            if (root && holdsContent()) listOf(plan.subject(at)) else emptyList()
        }

        is CheckPlan.Realm, is CheckPlan.RegistrationFailure, is CheckPlan.DiscoveryFailure -> {
            emptyList()
        }
    }
}

/** A patch is partial, so a rule about the whole record has no subject here and an omitted field has nothing to check. */
private fun CapturedAuthoringReads.contributionSubjects(
    plan: CheckPlan.Portable,
    at: ValueLocation,
    shape: ValueShape,
): List<CheckSubject> {
    val path = plan.recipe.relativePath
    if (path.segments.isEmpty()) return emptyList()
    val patch = contributionAt(plan.recipe.origin.owner, at, shape) ?: return emptyList()
    if (!matchesRepresentation(patch, path, plan.recipe.representationCondition)) return emptyList()
    return expand(at, path).filter(::isSupplied).map { location -> plan.subject(location, at) }
}

/**
 * The realm wide subjects of these extensions: one per realm and registration failure plan, and one discovery failure
 * per rule whose discovery did not finish at some node, with [unfinished]'s health of each node it did not finish at
 * together, in node order.
 */
internal fun ExtensionCatalog.realmSubjects(unfinished: Map<RuleId, Map<ValueLocation, ViewReadHealth>>): SubjectDiscovery {
    val subjects = mutableListOf<CheckSubject>()
    plans.forEach { plan ->
        if (plan is CheckPlan.Realm || plan is CheckPlan.RegistrationFailure ||
            plan is CheckPlan.Content
        ) {
            subjects += plan.subject(REALM_SUBJECT)
        }
        val health = unfinished[plan.rule] ?: return@forEach
        val diagnostics = CheckRunDiagnostics.of(plan.rule, "discovery")
        val outcome =
            health
                .toSortedMap(
                    compareBy({
                        it.resource.value
                    }, { it.path.toString() }),
                ).values
                .merged()
                .outcome(plan.rule.origin, diagnostics)
        val findings =
            if (outcome is CheckOutcome.IncompleteWrapper) {
                listOf(diagnostics.error(plan.rule.origin, "check_discovery_incomplete", outcome.reason, at = null))
            } else {
                emptyList()
            }
        subjects += CheckPlan.DiscoveryFailure(rule = plan.rule, outcome = outcome, findings = findings).subject(DISCOVERY_SUBJECT_KEY)
    }
    return SubjectDiscovery(subjects, unfinished.keys)
}

/** What discovery found at one node: its subjects, and the health of each rule whose discovery there did not finish. */
internal data class Discovered(
    val subjects: List<CheckSubject>,
    val unfinished: Map<RuleId, ViewReadHealth>,
)

/** These healths as one: every missing location, failure and reason for being incomplete, in order. */
private fun Collection<ViewReadHealth>.merged(): ViewReadHealth =
    ViewReadHealth(flatMap { it.missing }, flatMap { it.failures }, flatMap { it.incomplete })

internal data class SubjectDiscovery(
    val subjects: List<CheckSubject>,
    val incompleteRules: Set<RuleId>,
)

/** Whether this location keys a realm wide subject, which no resource's discovery finds. */
internal val ValueLocation.realmWide: Boolean get() = this == REALM_SUBJECT || this == DISCOVERY_SUBJECT_KEY

/**
 * One scheduled rule occurrence. [location] keys the check instance on the wire, where realm-wide
 * subjects use the reserved [REALM_SUBJECT] and [DISCOVERY_SUBJECT_KEY] because the check
 * instance contract requires a location.
 */
internal data class CheckSubject(
    val plan: CheckPlan,
    val location: ValueLocation,
    val ownerLocation: ValueLocation = location,
) {
    val id: CheckInstanceId = CheckInstanceId(rule = plan.rule, location = location)

    /** Location findings for this subject anchor to; realm-wide subjects have none. */
    val findingLocation: ValueLocation?
        get() =
            when (plan) {
                is CheckPlan.Simple, is CheckPlan.Portable, is CheckPlan.Each<*> -> location
                is CheckPlan.Content -> location.takeUnless { it.realmWide }
                is CheckPlan.Realm, is CheckPlan.RegistrationFailure, is CheckPlan.DiscoveryFailure -> null
            }
}

private fun CheckPlan.subject(location: ValueLocation): CheckSubject = CheckSubject(this, location)

private fun CheckPlan.subject(
    location: ValueLocation,
    ownerLocation: ValueLocation,
): CheckSubject = CheckSubject(this, location, ownerLocation)

private val DISCOVERY_SUBJECT_KEY = ValueLocation.of(ResourceId(value = "typewriter.discovery"), ValuePath.root.field("subjects"))
