package com.typewritermc.realm.authoring

import com.typewritermc.authoring.LocatedPortableValue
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
 * The saved values of one view, as edit expectations compare them. Facts never say what a name means or whether a
 * resource sits on a cycle; [GraphAnswers] do.
 */
internal interface AuthoringFacts {
    fun value(at: ValueLocation): DataValue?

    fun resource(id: ResourceId): AuthoringRecord?

    /** Whether [at] exists: the resource when its path is empty, otherwise the collection item or map row it ends at. */
    fun exists(at: ValueLocation): Boolean = if (at.path.segments.isEmpty()) resource(at.resource) != null else value(at) != null

    fun configuration(at: ValueLocation): TypeSelection? =
        if (at.path.segments.isEmpty()) {
            resource(at.resource)?.configuration
        } else {
            (value(at) as? DataValue.NamedWrapper)?.actualType?.let { TypeSelection.of(it) }
        }

    /** The types [resource] declares; empty when it declares none or does not exist. */
    fun types(resource: ResourceId): List<TypeDefinition> = resource(resource)?.types.orEmpty()

    fun resourceIds(): Set<ResourceId>

    fun links(
        resource: ResourceId,
        contract: RelationId,
        direction: TraversalDirection,
    ): Set<LinkProjection>
}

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

/** Facts of one view. Links are read per node from [linksAt], so reading one node's links judges only that node. */
internal class CapturedAuthoringFacts(
    private val resources: Map<ResourceId, AuthoringRecord>,
    // A fact may itself be requested by a derived type query. Only static declarations are safe here.
    private val codeCatalog: CheckedCatalog? = null,
    private val linksAt: (ResourceId, RelationId, TraversalDirection) -> Set<LinkProjection>,
) : AuthoringFacts {
    override fun value(at: ValueLocation): DataValue? = resources[at.resource]?.valueAt(at.path)

    /** A first write to a sibling leaves an inherited parent's effective type unchanged. */
    override fun configuration(at: ValueLocation): TypeSelection? {
        if (at.path.segments.isEmpty() || codeCatalog == null || value(at) != null) return super.configuration(at)
        val located = resources[at.resource]?.locateEffective(at, codeCatalog) as? LocatedPortableValue.Value
        return (located?.value as? DataValue.NamedWrapper)?.actualType?.let { TypeSelection.of(it) }
    }

    override fun resource(id: ResourceId): AuthoringRecord? = resources[id]

    override fun resourceIds(): Set<ResourceId> = resources.keys

    override fun links(
        resource: ResourceId,
        contract: RelationId,
        direction: TraversalDirection,
    ): Set<LinkProjection> = linksAt(resource, contract, direction)
}

/** The commit guard expectations a read of [identity] stands for in this view. */
internal fun AuthoringView.expectations(identity: InputIdentity): List<EditExpectation> =
    when (identity) {
        is InputIdentity.Value, is InputIdentity.Membership, is InputIdentity.Order -> {
            val at = identity.locationOf()
            listOf(EditExpectation.createValue(at = at, expected = facts.value(at)))
        }

        is InputIdentity.Form -> {
            listOf(EditExpectation.createConfiguration(at = identity.at, expected = facts.configuration(identity.at)))
        }

        is InputIdentity.Existence -> {
            val at = ValueLocation.of(identity.resource)
            listOf(EditExpectation.createExists(at = at, expected = facts.exists(at)))
        }

        is InputIdentity.Resource -> {
            listOf(EditExpectation.createResource(id = identity.resource, expected = facts.resource(identity.resource)))
        }

        is InputIdentity.Selection -> {
            listOf(EditExpectation.resourceIds(facts.resourceIds()))
        }

        is InputIdentity.Incoming -> {
            catalog.relations.filter { identity.relation == null || it.id == identity.relation }.map { contract ->
                EditExpectation.links(
                    identity.resource,
                    contract.id,
                    identity.direction,
                    facts.links(identity.resource, contract.id, identity.direction),
                )
            }
        }

        is InputIdentity.Types -> {
            listOf(EditExpectation.createTypes(resource = identity.resource, expected = facts.types(identity.resource)))
        }

        is InputIdentity.Catalog -> {
            emptyList()
        }
    }

private fun InputIdentity.locationOf(): ValueLocation =
    when (this) {
        is InputIdentity.Value -> at
        is InputIdentity.Membership -> at
        is InputIdentity.Order -> at
        else -> error("$this has no value location.")
    }

internal fun AuthoringFacts.actual(expected: EditExpectation): EditExpectation =
    when (expected) {
        is EditExpectation.ValueWrapper -> {
            EditExpectation.ValueWrapper(expected.value.copy(expected = value(expected.value.at)))
        }

        is EditExpectation.ResourceWrapper -> {
            EditExpectation.ResourceWrapper(expected.value.copy(expected = resource(expected.value.id)))
        }

        is EditExpectation.ExistsWrapper -> {
            EditExpectation.ExistsWrapper(expected.value.copy(expected = exists(expected.value.at)))
        }

        is EditExpectation.ConfigurationWrapper -> {
            EditExpectation.ConfigurationWrapper(expected.value.copy(expected = configuration(expected.value.at)))
        }

        is EditExpectation.ResourceIdsWrapper -> {
            EditExpectation.resourceIds(resourceIds())
        }

        is EditExpectation.LinksWrapper -> {
            EditExpectation.links(
                expected.value.resource,
                expected.value.contract,
                expected.value.direction,
                links(expected.value.resource, expected.value.contract, expected.value.direction),
            )
        }

        is EditExpectation.TypesWrapper -> {
            EditExpectation.createTypes(resource = expected.value.resource, expected = types(expected.value.resource))
        }

        else -> {
            unknownVariant(expected)
        }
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

internal fun AuthoringFacts.conflicts(expectations: List<EditExpectation>): List<ExpectationConflict> =
    expectations.mapNotNull { expected ->
        val actual = actual(expected)
        if (actual == expected) null else ExpectationConflict(expected = expected, actual = actual)
    }
