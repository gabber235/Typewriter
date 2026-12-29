package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.events.DeadlineSubscriberDefinition
import com.typewritermc.events.StoredVariableDefinition
import com.typewritermc.formula.check.CheckedExpression
import com.typewritermc.formula.check.FieldRead
import com.typewritermc.formula.check.FunctionCall
import com.typewritermc.formula.check.FunctionReference
import com.typewritermc.formula.check.ResourceRead
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.runs
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.library.BookDefinition
import com.typewritermc.live.DecidesLiveDefinition
import com.typewritermc.live.WatchedEntryDefinition
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.toSkir
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The warning that the formula at [site] rolls where nothing makes it roll again, or null. Changes roll anew for each
 * write, and a field of an entry for each event or chain. A function's body rolls for whoever calls it, so the caller is
 * warned.
 */
context(reads: RealmReads)
internal fun rolledOnce(site: FormulaSite): ContentFinding? {
    if (site.changes || site.body || rollsAgain(site)) return null
    val checked = reads.read(CheckFormula(site.at))?.takeIf { it.problems.isEmpty() } ?: return null
    if (!checked.tree.rolls(mutableSetOf())) return null
    return ContentFinding(
        code = "rolled_once",
        message = "This is rolled once and then stays the same. Roll it in changes to get a new one each time.",
        at = site.at,
        severity = DiagnosticSeverity.WARNING,
    )
}

/**
 * Whether each event or chain runs the formula at [site] anew. One that reads nothing of where it runs is the same for
 * everyone, and what is asked about a player or a stored value alone keeps its answer.
 */
context(reads: RealmReads)
internal fun rollsAgain(site: FormulaSite): Boolean {
    if (!site.runs) return false
    val authored = tracked()
    val type = authored.configuredType(site.at.resource) ?: return false
    return KEPT.none { authored.typeCatalog.isNominalSubtype(type, it) }
}

/** The types whose formulas are asked about a player or a stored value, never by an event or a chain. */
private val KEPT =
    listOf(
        BookDefinition.id,
        DecidesLiveDefinition.id,
        WatchedEntryDefinition.id,
        StoredVariableDefinition.id,
        DeadlineSubscriberDefinition.id,
    )

/** Whether evaluating this can roll. [fields] are the fields read of its value, so a function kept in one is found. */
context(reads: RealmReads)
private fun CheckedExpression.rolls(
    seen: MutableSet<ValueLocation>,
    fields: List<String> = emptyList(),
): Boolean =
    when (this) {
        is FunctionCall -> function.rolls || parts.any { it.rolls(seen) }
        is FunctionReference -> function.rolls
        is ResourceRead -> bodyRolls(id.toSkir(), fields, seen) || parts.any { it.rolls(seen) }
        is FieldRead -> target.rolls(seen, listOf(field) + fields)
        else -> parts.any { it.rolls(seen) }
    }

/** Whether the function body [resource] gives, or keeps at [fields] of what it gives, rolls. */
context(reads: RealmReads)
private fun bodyRolls(
    resource: ResourceId,
    fields: List<String>,
    seen: MutableSet<ValueLocation>,
): Boolean {
    val given = valuesOf(reads).export(resource) ?: ValueLocation.of(resource)
    val below = fields.fold(ValuePath.root) { path, field -> path.field(field) }.segments
    return reads
        .read(FormulasOf(given.resource))
        .filter { it.body && if (below.isEmpty()) it.holder == given else it.holder.path.endsWith(given.path, below) }
        .filter { seen.add(it.at) }
        .any { body -> reads.read(CheckFormula(body.at))?.tree?.rolls(seen) == true }
}

/** Whether this is [start] and then [below], with what a plain value is wrapped in between them. */
private fun ValuePath.endsWith(
    start: ValuePath,
    below: List<PathSegment>,
): Boolean =
    segments.size >= start.segments.size + below.size &&
        segments.take(start.segments.size) == start.segments &&
        segments.takeLast(below.size) == below
