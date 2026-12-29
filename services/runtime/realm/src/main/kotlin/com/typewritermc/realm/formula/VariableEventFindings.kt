package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.events.StoredVariableFields
import com.typewritermc.events.VariableLinks
import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.chain.ListedParameter
import com.typewritermc.formula.chain.parameters
import com.typewritermc.formula.check.PROTAGONIST_SLOT
import com.typewritermc.formula.check.Written
import com.typewritermc.formula.check.writes
import com.typewritermc.formula.check.written
import com.typewritermc.formula.execution.StartingFields
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.SourceEvaluationEnvironment
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.linksAtEnd
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What is wrong with how the entry [resource] follows a variable: a condition that reads what only an engine has, and
 * changes that lead back to what starts it, which would never come to rest. Read through [EntryFindings], which asks only
 * an entry that can follow a variable.
 */
internal data class VariableEventFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val variable = linksAtEnd(resource, VariableLinks.id, TraversalDirection.FORWARD).singleOrNull()?.second ?: return emptyList()
        if (keysOf(variable) == null) return emptyList()
        return buildList {
            addAll(liveConditions())
            if (reads.read(LeadsBack(resource))) {
                val message = "These changes lead back to `${nameOf(variable)}`, so they would start this event again without end."
                add(ContentFinding(EVENT_CYCLE, message, VariableSubscriberFields.changes.path.on(resource)))
            }
        }
    }

    /** The checker refuses a live value in the changes of any entry, but a condition may read one where an engine runs it. */
    context(reads: RealmReads)
    private fun liveConditions(): List<ContentFinding> =
        reads
            .read(FormulasOf(resource))
            .filter { site -> site.holder.path == VariableSubscriberFields.condition.path }
            .filter { site -> reads.read(CheckFormula(site.at))?.reads?.live == true }
            .map { site -> ContentFinding(EVENT_LIVE, LIVE_MESSAGE, site.at) }
}

/**
 * Whether the changes of the entry [resource] start it again, through what they write and the entries that follow that. It
 * reads the same query of each entry it starts, so the graph finds every group that starts each other.
 */
private data class LeadsBack(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<Boolean> {
    context(reads: RealmReads)
    override fun compute(): Boolean {
        val changes = VariableSubscriberFields.changes.path.on(resource)
        reads
            .read(FormulasOf(resource))
            .filter { it.holder == changes }
            .flatMap { site: FormulaSite -> reads.read(CheckFormula(site.at))?.written().orEmpty() }
            .flatMap { written -> startedBy(written) }
            .forEach { reads.read(LeadsBack(it)) }
        return false
    }

    context(reads: RealmReads)
    private fun startedBy(written: Written): List<ResourceId> =
        linksAtEnd(written.variable.toSkir(), VariableLinks.id, TraversalDirection.REVERSE).map { it.first }.filter { follower ->
            val starting = reads.read(StartingFields(follower))
            val fields = written.fields
            starting == null || fields == null || fields.any(starting::contains)
        }

    override fun onCycle(members: Set<GraphKey<*>>): Boolean = true
}

/** The keys of the variable [resource], or null when it is not a complete variable. */
context(reads: RealmReads)
private fun keysOf(resource: ResourceId): List<ListedParameter>? {
    val values = valuesOf(reads)
    if (values.resourceType(resource) == null) return null
    val listed = (values.value(StoredVariableFields.keys.path.on(resource)) as? Availability.Available)?.value
    return listed?.parameters()
}

/** Whether an event about the variable [resource] happens for a player, who is the key called so. Its links run where they are. */
context(reads: RealmReads)
internal fun isForPlayer(resource: ResourceId): Boolean =
    keysOf(resource).orEmpty().any { it.name == PROTAGONIST_SLOT && it.type == PLAYER }

context(reads: RealmReads)
internal fun nameOf(resource: ResourceId) = SourceEvaluationEnvironment(reads).resourceName(resource.toResourceId())

internal fun ValuePath.on(resource: ResourceId) = ValueLocation(resource = resource, path = this)

private val PLAYER = ProtagonistDefinition.id.use()

private const val EVENT_CYCLE = "variable_event_cycle"
private const val EVENT_LIVE = "variable_event_live"
private const val LIVE_MESSAGE = "The realm runs this event, so its condition cannot read a live value."
