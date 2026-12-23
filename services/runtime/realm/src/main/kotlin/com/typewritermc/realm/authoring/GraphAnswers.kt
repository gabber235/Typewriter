package com.typewritermc.realm.authoring

import com.typewritermc.authoring.LocatedPortableValue
import com.typewritermc.authoring.edit.AuthoringFacts
import com.typewritermc.authoring.edit.actual
import com.typewritermc.authoring.links
import com.typewritermc.authoring.locateEffective
import com.typewritermc.authoring.of
import com.typewritermc.authoring.resourceIds
import com.typewritermc.checking.InputIdentity
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.imprint.EntryTypeId
import com.typewritermc.types.actualType
import com.typewritermc.types.canonicalText
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.toSkir
import com.typewritermc.types.unknownVariant
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.authoring_facts.ExpectationConflict
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What names mean in [view] and which resources sit on a cycle, as the realm's graph answers them. Built only with the
 * [GraphWork] the answers count on, so an answer whose graph work goes uncounted does not compile.
 */
internal class GraphAnswers(
    private val view: AuthoringView,
    private val work: GraphWork,
) {
    /** What [name] means where the formula at [at] looks it up. */
    fun meaning(
        at: ValueLocation,
        name: String,
    ): List<ResourceId> = view.answers.nameAt(view, at, name, work)

    /** Whether [resource] sits on a cycle of [relation]'s links. */
    fun onCycle(
        resource: ResourceId,
        relation: RelationId,
    ): Boolean = view.answers.onCycle(view, resource, relation, work)

    /** Why no engine runs entries of [type] in this view, or nothing when one does or nothing is known. */
    fun coverage(type: TypeDefinitionId): List<String> = view.coverage.unrun[EntryTypeId(type.canonicalText)].orEmpty()

    /** Where the value naming [resource] gives sits, as its hooks export it, or null when naming it gives a reference. */
    fun export(resource: ResourceId): CompiledExport? = view.answers.exportOf(view, resource, work)
}

/**
 * Whether everything a check read still holds here: each fact as these facts have it, and what each name means, which
 * resources sit on a cycle and which entry types no engine runs as [answers] say.
 */
internal fun AuthoringFacts.holds(
    evidence: List<CheckEvidence>,
    answers: GraphAnswers,
): Boolean =
    evidence.all { entry ->
        when (entry) {
            is CheckEvidence.FactWrapper -> actual(entry.value) == entry.value
            is CheckEvidence.ScopeWrapper -> answers.meaning(entry.value.at, entry.value.name) == entry.value.expected
            is CheckEvidence.CycleWrapper -> answers.onCycle(entry.value.resource, entry.value.relation) == entry.value.expected
            is CheckEvidence.CoverageWrapper -> answers.coverage(entry.value.entryType) == entry.value.unrun
            else -> unknownVariant(entry)
        }
    }
