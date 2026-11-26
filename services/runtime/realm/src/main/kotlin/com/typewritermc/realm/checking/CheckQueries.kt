package com.typewritermc.realm.checking

import com.typewritermc.authoring.of
import com.typewritermc.failures.rethrowExceptional
import com.typewritermc.formula.graph.EachTable
import com.typewritermc.formula.graph.Fold
import com.typewritermc.formula.graph.QueryControl
import com.typewritermc.realm.authoring.AuthoredValues
import com.typewritermc.realm.authoring.RealmEnvironment
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.RealmServices
import com.typewritermc.realm.authoring.ValueShape
import com.typewritermc.realm.authoring.ViewReadHealth
import com.typewritermc.realm.authoring.ViewReadLimits
import com.typewritermc.realm.authoring.evidence
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.generation
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.realm.formula.ContentFindings
import com.typewritermc.realm.formula.HoldsContent
import com.typewritermc.realm.formula.NameAt
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.checking.CheckInstanceId
import skirout.editor.v1.checking.CheckOutcome
import skirout.editor.v1.checking.CheckResult
import skirout.editor.v1.checking.CheckTicket
import skirout.editor.v1.checking.FindingSet
import skirout.editor.v1.checking.FindingStatus
import skirout.editor.v1.diagnostic.Diagnostic
import skirout.editor.v1.type_catalog.RuleId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The check subjects of each resource, one row per resource root, left out where it has none: what every plan
 * discovers on it through tracked readers, so a commit rediscovers only the resources whose reads it changed.
 */
internal data object SubjectsOf : EachTable<RealmEnvironment, ValueLocation, ValueShape, Discovered> {
    override val source = AuthoredValues

    context(reads: RealmReads)
    override fun derive(
        key: ValueLocation,
        row: ValueShape,
    ): Discovered? {
        if (key.path.segments.isNotEmpty()) return null
        val discovered = extensions.discoverSubjectsOn(key.resource, { tracked() }) { reads.read(HoldsContent(key.resource)) }
        return discovered.takeUnless { it.subjects.isEmpty() && it.unfinished.isEmpty() }
    }
}

/**
 * Per rule whose discovery did not finish on some resource, the health of each resource it did not finish on. A commit
 * folds in only the resources it rediscovered; unfinished discovery is rare, so copying its few entries costs little.
 */
internal data object UnfinishedDiscovery :
    Fold<RealmEnvironment, ValueLocation, Discovered, Map<RuleId, Map<ResourceId, ViewReadHealth>>> {
    override val table = SubjectsOf
    override val empty: Map<RuleId, Map<ResourceId, ViewReadHealth>> = emptyMap()

    override fun add(
        total: Map<RuleId, Map<ResourceId, ViewReadHealth>>,
        key: ValueLocation,
        row: Discovered,
    ) = row.unfinished.entries.fold(total) { sum, (rule, health) -> sum + (rule to sum[rule].orEmpty() + (key.resource to health)) }

    override fun remove(
        total: Map<RuleId, Map<ResourceId, ViewReadHealth>>,
        key: ValueLocation,
        row: Discovered,
    ) = row.unfinished.keys.fold(total) { sum, rule ->
        val left = sum[rule].orEmpty() - key.resource
        if (left.isEmpty()) sum - rule else sum + (rule to left)
    }
}

/** The realm wide check subjects, and the rules whose discovery did not finish. */
internal data object RealmSubjects : RealmQuery<SubjectDiscovery> {
    context(reads: RealmReads)
    override fun compute(): SubjectDiscovery = extensions.realmSubjects(reads.read(UnfinishedDiscovery).total)
}

/**
 * One check occurrence's subject. A firewall for reruns and for evidence: a new subject on the same resource leaves
 * every other subject equal, and evidence does not walk into it, so discovery's reads are no check's evidence.
 */
internal data class SubjectOf(
    val instance: CheckInstanceId,
) : RealmQuery<CheckSubject?> {
    context(reads: RealmReads)
    override fun compute(): CheckSubject? {
        val subjects =
            if (instance.location.realmWide) {
                reads.read(RealmSubjects).subjects
            } else {
                reads.read(SubjectsOf.row(ValueLocation.of(instance.location.resource)))?.subjects.orEmpty()
            }
        return subjects.firstOrNull { it.id == instance }
    }
}

/**
 * What one check occurrence found, with its evidence. It walks the run's reads only when it computes, and reads again
 * whenever what that walk found could change, so the evidence it keeps is current even where the run's result stayed
 * equal. A run that failed outside extension code finds its failure finding at the subject.
 */
internal data class CheckFound(
    val instance: CheckInstanceId,
) : RealmQuery<Found> {
    context(reads: RealmReads)
    override fun compute(): Found {
        val run = CheckRun(instance)
        return try {
            Found(reads.read(run), run.evidence())
        } catch (failure: Throwable) {
            if (failure is QueryControl) throw failure
            failure.rethrowExceptional()
            val subject = checkNotNull(reads.read(SubjectOf(instance))) { "A check was read for an unknown instance." }
            Found(subject.failedRun(CheckTicket(instance = instance, catalog = generation), failure), emptyList())
        }
    }
}

/** What a check found and the evidence that supports it. */
internal data class Found(
    val result: CheckRunResult,
    val evidence: List<CheckEvidence>,
) {
    fun toFindingSet(status: FindingStatus): FindingSet = result.toFindingSet(evidence, status)

    fun toCheckResult(): CheckResult = result.toCheckResult(evidence)
}

/**
 * The findings of every check whose subject a resource holds, by instance, one row per resource root with subjects.
 * A row is derived again only when one of its checks or its subjects may have changed, so a watch over it names the
 * resources whose findings a commit could change.
 */
internal data object CheckFindings : EachTable<RealmEnvironment, ValueLocation, Discovered, Map<CheckInstanceId, Found>> {
    override val source = SubjectsOf

    context(reads: RealmReads)
    override fun derive(
        key: ValueLocation,
        row: Discovered,
    ): Map<CheckInstanceId, Found>? = row.subjects.associate { it.id to reads.read(CheckFound(it.id)) }.ifEmpty { null }
}

/** One check occurrence. The id is the whole key; a pass only asks for ids it discovered at its own revision. */
internal data class CheckRun(
    val instance: CheckInstanceId,
) : RealmQuery<CheckRunResult> {
    context(reads: RealmReads)
    override fun compute(): CheckRunResult {
        val subject = checkNotNull(reads.read(SubjectOf(instance))) { "A check run was read for an unknown instance." }
        val evaluator = CheckEvaluator(RealmCheckInputs()) { resource -> reads.read(ContentFindings(resource)) }
        return evaluator.evaluate(subject, CheckTicket(instance = instance, catalog = generation), tracked())
    }

    /** What this run read at this revision, also through a memo, as its evidence. Which checks exist is not what a check read. */
    context(reads: RealmReads)
    fun evidence(): List<CheckEvidence> = evidence { it is SubjectOf }
}

/** What one run found. It keeps no evidence, because early cutoff could keep it while a value below changed; [Found] does. */
internal data class CheckRunResult(
    val ticket: CheckTicket,
    val outcome: CheckOutcome,
    val findings: List<Diagnostic>,
) {
    fun toFindingSet(
        evidence: List<CheckEvidence>,
        status: FindingStatus,
    ): FindingSet = FindingSet(ticket = ticket, evidence = evidence, outcome = outcome, findings = findings, status = status)

    fun toCheckResult(evidence: List<CheckEvidence>): CheckResult =
        CheckResult(ticket = ticket, outcome = outcome, evidence = evidence, findings = findings)
}

/** The result of a run that failed outside extension code: its failure finding at the subject. */
internal fun CheckSubject.failedRun(
    ticket: CheckTicket,
    failure: Throwable,
): CheckRunResult =
    CheckRunResult(
        ticket = ticket,
        outcome =
            CheckOutcome.FailedWrapper(
                listOf(
                    CheckRunDiagnostics.of(id).error(
                        plan.rule.origin,
                        "check_callback_failed",
                        failure.message ?: failure::class.simpleName.orEmpty(),
                        findingLocation,
                    ),
                ),
            ),
        findings = emptyList(),
    )

/**
 * The services a realm's view store gives its queries: the check runtime's predicates, [limits] on each read, and the
 * formula scopes' name lookup.
 */
fun checkingServices(limits: ViewReadLimits = ViewReadLimits()): RealmServices =
    RealmServices(RealmSelectionPredicateEvaluator(), limits) { at, name -> NameAt(at, name) }
