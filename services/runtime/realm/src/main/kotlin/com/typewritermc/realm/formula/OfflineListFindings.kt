package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.events.GoesOnForPlayersFields
import com.typewritermc.events.StoredVariableDefinition
import com.typewritermc.formula.InputValue
import com.typewritermc.formula.chain.filledIn
import com.typewritermc.formula.check.CheckedExpression
import com.typewritermc.formula.check.EveryRow
import com.typewritermc.formula.check.FormulaOutput
import com.typewritermc.formula.check.LocalRead
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.check.ResourceRead
import com.typewritermc.formula.check.ThingRead
import com.typewritermc.formula.check.keptValue
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.linksAtEnd
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.named
import com.typewritermc.types.toSkir
import com.typewritermc.types.walk
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The warning that the list [resource] goes on for can have players who are offline, whom it passes over. Read through
 * [EntryFindings], which asks only an entry that goes on for a list.
 */
internal data class OfflineListFindings(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val who = GoesOnForPlayersFields.who.path.on(resource)
        val site = reads.read(FormulasOf(resource)).firstOrNull { it.holder == who } ?: return emptyList()
        if (!reads.read(HasStoredPlayers(site.at))) return emptyList()
        val list = site.formula.source.takeIf { SHORT.matches(it) } ?: "players"
        val message =
            "This list can have players who are offline, whom this passes over. A change reaches them too, such as " +
                "`$list.forEach { it.coins += 25 }`."
        return listOf(ContentFinding(LIST_OFFLINE, message, site.at, severity = DiagnosticSeverity.WARNING))
    }
}

/**
 * Whether what the formula at [at] gives, or the `let` called [kept] in the changes there, can have players that were read
 * from what is stored. Those can be offline, where a player that an event brought is not. It follows Definitions and what
 * the chain brings to where they are written.
 */
private data class HasStoredPlayers(
    val at: ValueLocation,
    val kept: String? = null,
) : RealmQuery<Boolean> {
    context(reads: RealmReads)
    override fun compute(): Boolean {
        val checked = reads.read(CheckFormula(at))?.takeIf { it.problems.isEmpty() } ?: return false
        val given = if (kept == null) checked.tree else checked.keptValue(kept) ?: return false
        return given.hasStoredPlayers(checked.reads.outputs)
    }

    /** What only leads back to itself brings nobody. */
    override fun onCycle(members: Set<GraphKey<*>>): Boolean = false
}

context(reads: RealmReads)
private fun CheckedExpression.hasStoredPlayers(outputs: Set<FormulaOutput>): Boolean {
    // Whatever a condition or a number was made from, no player comes out of it.
    val given = (type as? TypeUse.NullableWrapper)?.value?.value ?: type
    if (given is TypeUse.ScalarWrapper) return false
    val found =
        when (this) {
            is EveryRow -> true
            is ThingRead -> type.hasPlayers
            is ResourceRead -> readsStoredPlayers()
            is LocalRead -> OutputName.of(name)?.let { read -> outputs.firstOrNull { it.name == read } }?.bringsStoredPlayers() == true
            else -> false
        }
    return found || parts.any { it.hasStoredPlayers(outputs) }
}

private val TypeUse.hasPlayers: Boolean get() = walk().any { it.named?.definition == ProtagonistDefinition.id }

context(reads: RealmReads)
private fun ResourceRead.readsStoredPlayers(): Boolean {
    val read = id.toSkir()
    val isVariable = tracked().configuredType(read)?.let { tracked().typeCatalog.isNominalSubtype(it, StoredVariableDefinition.id) }
    return if (isVariable == true) type.hasPlayers else reads.read(FormulasOf(read)).any { reads.read(HasStoredPlayers(it.at)) }
}

/** Whether the changes that keep this, or a link that fills it in, take it from what is stored. */
context(reads: RealmReads)
private fun FormulaOutput.bringsStoredPlayers(): Boolean {
    if (!isNamed || !type.hasPlayers) return false
    val producer = name.producer.toSkir()
    if (!isInput) {
        val changes = tracked().configuredType(producer)?.let { declaredChains().keepingField(it) } ?: return false
        return hasStoredPlayers(ValueLocation.of(producer, ValuePath.root.field(changes)), name.output)
    }
    return extensions.chains.relations.flatMap { linksAtEnd(producer, it, TraversalDirection.REVERSE) }.any { link ->
        val stored = link.firstLocation ?: return@any false
        val at = ValueLocation.of(link.first, ValuePath(segments = stored.segments.dropLast(1)))
        val filled = (tracked().authoredValue(at) as? Availability.Available)?.value?.filledIn().orEmpty()
        filled.filter { it.input == name.output }.any { value ->
            val cell = at.path.field(value.field).item(value.item)
            hasStoredPlayers(at.copy(path = cell.field(InputValue<*>::value.name)))
        }
    }
}

context(reads: RealmReads)
private fun hasStoredPlayers(
    holder: ValueLocation,
    kept: String? = null,
): Boolean =
    reads.read(FormulasOf(holder.resource)).firstOrNull { it.holder == holder }?.let { reads.read(HasStoredPlayers(it.at, kept)) } == true

private val SHORT = Regex("[\\w.()]{1,40}")
private const val LIST_OFFLINE = "list_offline"
