package com.typewritermc.realm.checking

import com.typewritermc.authoring.edit.ViewReadHealth
import com.typewritermc.authoring.edit.ViewReadLimits
import com.typewritermc.failures.rethrowExceptional
import com.typewritermc.formula.graph.EachTable
import com.typewritermc.formula.graph.Fold
import com.typewritermc.formula.graph.QueryControl
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.formula.values.ValueShape
import com.typewritermc.realm.authoring.RealmEnvironment
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.RealmServices
import com.typewritermc.realm.authoring.evidence
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.generation
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.realm.formula.ContentFindings
import com.typewritermc.realm.formula.FormulaValues
import com.typewritermc.realm.formula.HoldsContent
import com.typewritermc.realm.formula.NameAt
import com.typewritermc.realm.formula.RealmStructure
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
import skirout.editor.v1.type_catalog.ValuePath

/**
 * The check subjects at each authored node, left out where it has none: what every plan discovers there through
 * tracked readers, so a commit rediscovers only the nodes whose reads it changed, such as the nodes of one added item.
 */
internal data object SubjectsOf : EachTable<RealmEnvironment, ValueLocation, ValueShape, Discovered> {
    override val source = RecordValues

    /** A check matches a resource at its root, and a value only where a nominal type wraps it. */
    override fun covers(
        key: ValueLocation,
        row: ValueShape,
    ): Boolean = key.path.segments.isEmpty() || row is ValueShape.Named

    context(reads: RealmReads)
    override fun derive(
        key: ValueLocation,
        row: ValueShape,
    ): Discovered? {
        val discovered = extensions.discoverSubjectsAt(key, row, { tracked() }) { reads.read(HoldsContent(key.resource)) }
        return discovered.takeUnless { it.subjects.isEmpty() && it.unfinished.isEmpty() }
    }
}

/**
 * Per rule whose discovery did not finish at some node, the health of each node it did not finish at. A commit folds in
 * only the nodes it rediscovered; unfinished discovery is rare, so copying its few entries costs little.
 */
internal data object UnfinishedDiscovery :
    Fold<RealmEnvironment, ValueLocation, Discovered, Map<RuleId, Map<ValueLocation, ViewReadHealth>>> {
    override val table = SubjectsOf
    override val empty: Map<RuleId, Map<ValueLocation, ViewReadHealth>> = emptyMap()

    override fun add(
        total: Map<RuleId, Map<ValueLocation, ViewReadHealth>>,
        key: ValueLocation,
        row: Discovered,
    ) = row.unfinished.entries.fold(total) { sum, (rule, health) -> sum + (rule to sum[rule].orEmpty() + (key to health)) }

    override fun remove(
        total: Map<RuleId, Map<ValueLocation, ViewReadHealth>>,
        key: ValueLocation,
        row: Discovered,
    ) = row.unfinished.keys.fold(total) { sum, rule ->
        val left = sum[rule].orEmpty() - key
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
        if (instance.location.realmWide) return reads.read(RealmSubjects).subjects.firstOrNull { it.id == instance }
        // A subject sits at the node that found it or, for a portable rule, below it: the nearest row that lists it.
        return instance.location.selfAndAncestors().firstNotNullOfOrNull { node ->
            reads.read(SubjectsOf.row(node))?.subjects?.firstOrNull { it.id == instance }
        }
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
        return runCatching { Found(reads.read(run), run.evidence()) }.getOrElse { failure ->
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
 * The findings of every check whose subject a node found, by instance, one row per node with subjects. A row is derived
 * again only when one of its checks or its subjects may have changed, so a watch over it names the nodes whose findings
 * a commit could change.
 */
internal data object CheckFindings : EachTable<RealmEnvironment, ValueLocation, Discovered, Map<CheckInstanceId, Found>> {
    override val source = SubjectsOf

    context(reads: RealmReads)
    override fun derive(
        key: ValueLocation,
        row: Discovered,
    ): Map<CheckInstanceId, Found>? = row.subjects.associate { it.id to reads.read(CheckFound(it.id)) }.ifEmpty { null }
}

/** [this] and every location above it in its resource, nearest first. */
private fun ValueLocation.selfAndAncestors(): List<ValueLocation> =
    (path.segments.size downTo 0).map { size -> copy(path = ValuePath(segments = path.segments.take(size))) }

/** One check occurrence. The id is the whole key; a pass only asks for ids it discovered at its own revision. */
internal data class CheckRun(
    val instance: CheckInstanceId,
) : RealmQuery<CheckRunResult> {
    context(reads: RealmReads)
    override fun compute(): CheckRunResult {
        val subject = checkNotNull(reads.read(SubjectOf(instance))) { "A check run was read for an unknown instance." }
        val evaluator =
            CheckEvaluator(
                RealmCheckInputs(),
            ) { at -> if (at.realmWide) reads.read(RealmStructure) else reads.read(ContentFindings(at.resource)) }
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
 * formula scopes' name lookup and value reads.
 */
fun checkingServices(limits: ViewReadLimits = ViewReadLimits()): RealmServices =
    RealmServices(
        RealmSelectionPredicateEvaluator(),
        limits,
        names = { at, name, book -> NameAt(at, name, book) },
        values = FormulaValues,
    )
