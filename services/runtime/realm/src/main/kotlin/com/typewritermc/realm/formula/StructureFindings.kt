package com.typewritermc.realm.formula

import com.typewritermc.authoring.RealmRootDefinition
import com.typewritermc.authoring.RealmSectionDefinition
import com.typewritermc.authoring.id
import com.typewritermc.authoring.of
import com.typewritermc.formula.graph.IndexTable
import com.typewritermc.formula.graph.Table
import com.typewritermc.realm.authoring.AuthoredValues
import com.typewritermc.realm.authoring.OnCycle
import com.typewritermc.realm.authoring.RealmEnvironment
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.ResourceKey
import com.typewritermc.realm.authoring.ValueShape
import com.typewritermc.realm.authoring.codeCatalog
import com.typewritermc.realm.authoring.linksAtEnd
import com.typewritermc.realm.authoring.ownershipRelations
import com.typewritermc.realm.authoring.relations
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.canonicalText
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.definition
import com.typewritermc.types.isAcyclic
import com.typewritermc.types.use
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.catalog.EndpointCardinality
import skirout.editor.v1.catalog.EndpointDefinition
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Every resource that owns [resource], whichever side holds each ownership link, in id order. More than one is a
 * structure finding; [OwnerOf] reads such a resource as having no owner.
 */
internal data class OwnersOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ResourceId>> {
    context(reads: RealmReads)
    override fun compute(): List<ResourceId> =
        ownershipRelations
            .flatMap { linksAtEnd(resource, it.id, TraversalDirection.REVERSE) }
            .map { it.first }
            .distinct()
            .sortedBy { it.value }
}

/**
 * The structure findings of one resource: more than one owner or none, more links at one of its ends than the end
 * allows, a cycle through an acyclic relation it sits on, and a second realm root or section of its type. Each rule
 * reads only the ends of [resource] it names, and only for relations its type can take part in.
 */
internal data class StructureOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val authored = tracked()
        val type = authored.configuredType(resource) ?: return emptyList()
        val catalog = authored.typeCatalog
        val at = ValueLocation.of(resource)
        return buildList {
            val owners = reads.read(OwnersOf(resource))
            if (owners.size > 1) {
                add(ContentFinding("multiple_immediate_owners", "This resource has ${owners.size} owners; it needs exactly one.", at))
            }
            val ownable = ownershipRelations.any { it.second.admits(type, catalog) }
            if (owners.isEmpty() && ownable && !catalog.isA(type, RealmRootDefinition.id)) {
                add(ContentFinding("owner_required", "This resource has no owner.", at))
            }
            relations.forEach { contract -> addAll(endFindings(contract, type, catalog, at)) }
            singletonKey(type, catalog)?.let { key ->
                if (reads.read(Singletons.row(key)).orEmpty().size > 1) {
                    add(ContentFinding("singleton_exists", "The realm has more than one ${key.canonicalText}; it allows one.", at))
                }
            }
        }
    }

    context(reads: RealmReads)
    private fun endFindings(
        contract: RelationContract,
        type: TypeDefinitionId,
        catalog: CheckedCatalog,
        at: ValueLocation,
    ): List<ContentFinding> =
        buildList {
            if (contract.second.admits(type, catalog)) {
                val into = linksAtEnd(resource, contract.id, TraversalDirection.REVERSE)
                if (contract.first.cardinality == EndpointCardinality.ONE && into.size > 1) {
                    add(
                        ContentFinding(
                            "first_endpoint_cardinality_exceeded",
                            "This resource is linked through ${contract.id.value} ${into.size} times; it allows one.",
                            at,
                        ),
                    )
                }
                if (contract.isAcyclic && into.isNotEmpty() && reads.read(OnCycle(resource, contract.id))) {
                    add(ContentFinding("relation_cycle", "This resource is on a cycle through ${contract.id.value}.", at))
                }
            }
            if (contract.second.cardinality == EndpointCardinality.ONE && contract.first.admits(type, catalog)) {
                val out = linksAtEnd(resource, contract.id, TraversalDirection.FORWARD)
                if (out.size > 1) {
                    add(
                        ContentFinding(
                            "second_endpoint_cardinality_exceeded",
                            "This resource links through ${contract.id.value} ${out.size} times; it allows one.",
                            at,
                        ),
                    )
                }
            }
        }
}

/** Resources filed by the singleton they are: the realm root, or a concrete section type. */
internal data object Singletons : IndexTable<RealmEnvironment, ValueLocation, ValueShape, TypeDefinitionId, ResourceId> {
    override val source: Table<RealmEnvironment, ValueLocation, ValueShape> = AuthoredValues

    override fun path(key: TypeDefinitionId): List<Any> = listOf(key)

    context(reads: RealmReads)
    override fun entries(
        key: ValueLocation,
        row: ValueShape,
    ): Map<TypeDefinitionId, ResourceId> {
        val root = row as? ValueShape.Root ?: return emptyMap()
        if (key.path.segments.isNotEmpty()) return emptyMap()
        return singletonKey(root.configuration.definition, codeCatalog.checked)?.let { mapOf(it to key.resource) }.orEmpty()
    }
}

/** Each singleton the catalog declares that the realm has none of: the root, when the catalog has one, and each concrete section type. */
internal data object RealmStructure : RealmQuery<List<ContentFinding>> {
    context(reads: RealmReads)
    override fun compute(): List<ContentFinding> {
        val catalog = codeCatalog.checked
        if (!catalog.declaresRealmRoot()) return emptyList()
        return (listOf(RealmRootDefinition.id) + catalog.sectionTypes().map { it.definition })
            .filter { reads.read(Singletons.row(it)).isNullOrEmpty() }
            .map { ContentFinding("singleton_required", "The realm has no ${it.canonicalText}.", REALM_SUBJECT) }
    }
}

/** Whether a resource of [type] may be this end of a link. An end that names no type admits every resource. */
private fun EndpointDefinition.admits(
    type: TypeDefinitionId,
    catalog: CheckedCatalog,
): Boolean = resource.definition.let { it == null || catalog.isA(type, it) }

private fun CheckedCatalog.isA(
    type: TypeDefinitionId,
    of: TypeDefinitionId,
): Boolean = type == of || isNominalSubtype(type, of)

/** The singleton a resource of [type] is: the realm root, a concrete section type, or none. */
private fun singletonKey(
    type: TypeDefinitionId,
    catalog: CheckedCatalog,
): TypeDefinitionId? =
    when {
        catalog.isA(type, RealmRootDefinition.id) -> RealmRootDefinition.id
        catalog.isNominalSubtype(type, RealmSectionDefinition.id) -> type
        else -> null
    }

/** Whether this catalog declares a usable realm root, without which a realm has no structure to provision or require. */
internal fun CheckedCatalog.declaresRealmRoot(): Boolean = readyOrNull(RealmRootDefinition.id.use()) != null

/** Each concrete realm section type this catalog declares: the realm holds exactly one resource of each. */
internal fun CheckedCatalog.sectionTypes(): List<NamedTypeUse> =
    readyOrNull(RealmSectionDefinition.id.use())
        ?.let(::concreteForms)
        .orEmpty()
        .map { (it.use as TypeUse.NamedWrapper).value }

private fun CheckedCatalog.readyOrNull(use: TypeUse): CheckedType? = (resolve(use) as? Resolution.Ready)?.value
