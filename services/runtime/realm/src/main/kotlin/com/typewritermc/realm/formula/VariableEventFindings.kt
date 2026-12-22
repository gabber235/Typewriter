package com.typewritermc.realm.formula

import com.typewritermc.events.VariableLinks
import com.typewritermc.events.VariableSubscriberDefinition
import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.check.writes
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
import com.typewritermc.types.named
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What is wrong with how [resource] follows a variable: one kept for something no player stands for, one everyone shares
 * while the event needs a player, a condition that reads what only an engine has, and changes that lead back to the
 * variable, which would never come to rest.
 */
internal data class VariableEventFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val record = valuesOf(reads).record(resource) ?: return emptyList()
        if (!valuesOf(reads).catalog.isNominalSubtype(record.configuration.definition, VariableSubscriberDefinition.id)) return emptyList()
        val variable = linksAtEnd(resource, VariableLinks.id, TraversalDirection.FORWARD).singleOrNull()?.second ?: return emptyList()
        val keptPer = keyOf(variable) ?: return emptyList()
        return buildList {
            when (keptPer) {
                PLAYER -> Unit
                SHARED -> addAll(withoutPlayer(variable))
                else -> add(ContentFinding(EVENT_KEY, KEY_MESSAGE, VariableSubscriberFields.variable.path.on(resource)))
            }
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

    context(reads: RealmReads)
    private fun withoutPlayer(variable: ResourceId): List<ContentFinding> =
        reads
            .read(FormulasOf(resource))
            .filter { site -> RUN_ON_REALM.any { site.holder.path == it } }
            // A variable kept per player is read for the protagonist too.
            .filter { site ->
                PROTAGONIST in
                    reads
                        .read(CheckFormula(site.at))
                        ?.reads
                        ?.context
                        .orEmpty()
            }.map { site ->
                val message = "Everyone shares `${nameOf(variable)}`, so its event has no player whose values this could use."
                ContentFinding(EVENT_WITHOUT_PLAYER, message, site.at)
            }
}

/**
 * Whether the changes of the entry [resource] start it again, through the variables they write and the entries that
 * follow those. It reads the same query of each entry it starts, so the graph finds every group that starts each other.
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
            .flatMap { site: FormulaSite -> reads.read(CheckFormula(site.at))?.writes().orEmpty() }
            .flatMap { linksAtEnd(it.toSkir(), VariableLinks.id, TraversalDirection.REVERSE) }
            .forEach { reads.read(LeadsBack(it.first)) }
        return false
    }

    override fun onCycle(members: Set<GraphKey<*>>): Boolean = true
}

/** What the variable [resource] keeps a value for each of, or null when it is not a complete variable. */
context(reads: RealmReads)
private fun keyOf(resource: ResourceId): TypeUse? =
    valuesOf(reads)
        .resourceType(resource)
        ?.use
        ?.named
        ?.arguments
        ?.firstOrNull()

context(reads: RealmReads)
private fun nameOf(resource: ResourceId) = SourceEvaluationEnvironment(reads).resourceName(resource.toResourceId())

private fun ValuePath.on(resource: ResourceId) = ValueLocation(resource = resource, path = this)

private val PLAYER = ProtagonistDefinition.id.use()
private val SHARED = ScalarKind.UNIT.use
private val RUN_ON_REALM = listOf(VariableSubscriberFields.condition.path, VariableSubscriberFields.changes.path)
private const val PROTAGONIST = "protagonist"
private const val EVENT_KEY = "variable_event_key"
private const val EVENT_WITHOUT_PLAYER = "variable_event_without_player"
private const val EVENT_CYCLE = "variable_event_cycle"
private const val EVENT_LIVE = "variable_event_live"
private const val KEY_MESSAGE = "An event can only follow a variable kept for each player or shared by everyone."
private const val LIVE_MESSAGE = "The realm runs this event, so its condition cannot read a live value."
