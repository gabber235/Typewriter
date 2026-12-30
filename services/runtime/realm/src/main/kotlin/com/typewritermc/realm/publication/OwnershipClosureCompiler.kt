package com.typewritermc.realm.publication

import com.typewritermc.authoring.AuthoringOnlyDefinition
import com.typewritermc.authoring.CompilationUnitDefinition
import com.typewritermc.authoring.descendants
import com.typewritermc.authoring.edit.projectionKey
import com.typewritermc.authoring.edit.sortedByKeyOnce
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.authoring.text
import com.typewritermc.engine.ContentDigest
import com.typewritermc.engine.RESOURCE_GRAPH_FORMAT_REVISION
import com.typewritermc.engine.ResourceGraphCompileResult
import com.typewritermc.engine.Root
import com.typewritermc.engine.canonicalized
import com.typewritermc.engine.semanticDigest
import com.typewritermc.engine.storedTypes
import com.typewritermc.library.BookDefinition
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.ImportedBooks
import com.typewritermc.realm.authoring.judgedLinksAt
import com.typewritermc.realm.authoring.linksAtEnd
import com.typewritermc.services.libs.utils.sha256Hex
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.catalog.mapTypeUses
import com.typewritermc.types.catalog.runtimeDefinitions
import com.typewritermc.types.endpoint
import com.typewritermc.types.named
import com.typewritermc.types.ownsResources
import com.typewritermc.types.relation
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.compiled_content.CompilationContext
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledEdgeOrigin
import skirout.editor.v1.compiled_content.CompiledResource
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.compiled_content.ResourceGraphShard
import skirout.editor.v1.compiled_content.RuntimeCompilationFacts
import skirout.editor.v1.compiled_content.RuntimeRelationFact
import skirout.editor.v1.diagnostic.Diagnostic
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.DiagnosticId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.RuleOrigin
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Compiles a compilation unit and its ownership closure from one assessed authoring view.
 *
 * The closure stops at nested compilation units: each is its own shard, reached from this one through an edge. What is
 * [com.typewritermc.authoring.AuthoringOnly] is left out, with what only it owns and every list or set item naming it.
 * The shard includes scalar resource records, each with the export its dynamic hooks declare, native binding
 * evidence, incident relation edges, and the runtime declaration closure. Edges may refer outside the shard so the
 * engine can assemble the complete publication graph. The input fingerprint identifies captured authoring inputs; the
 * shard semantic digest identifies canonical runtime facts and is separate from its serialized blob digest.
 */
internal class OwnershipClosureCompiler(
    private val ownershipRelations: Set<RelationId>,
    private val readiness: Map<ResourceId, ResourceReadiness>,
    private val formatRevision: Int = RESOURCE_GRAPH_FORMAT_REVISION,
) {
    context(snapshot: AuthoringView)
    fun compile(root: ResourceId): ResourceGraphCompileResult {
        val (owned, ownersOf, links, leftOut, imports) = snapshot.judgedClosure(root, ownershipRelations)
        val diagnostics = mutableListOf<Diagnostic>()
        // A resource is published in one shard only, so one with more than one owner blocks every closure it is in.
        owned.filter { it != root && ownersOf[it].orEmpty().size > 1 }.forEach { child ->
            diagnostics +=
                compilationDiagnostic("multiple_immediate_owners", "Resource ${child.value} has more than one owner.", source = child)
        }
        val projectedEdges =
            links.map { projection ->
                CompiledEdge(
                    source = CompiledResourceKey(source = projection.first, context = CompilationContext.Root),
                    target = CompiledResourceKey(source = projection.second, context = CompilationContext.Root),
                    origin =
                        CompiledEdgeOrigin.createRelation(
                            relation = projection.contract,
                            firstLocation = projection.firstLocation,
                            secondLocation = projection.secondLocation,
                            inlet = projection.inlet,
                        ),
                )
            }
        val resources = owned.mapNotNull { id -> snapshot.resources[id]?.let { id to it } }.sortedBy { it.first.value }
        val published = resources.map { (id, record) -> id to record.withoutItemsNaming(leftOut) }
        published.forEach { (id, record) ->
            DataValue
                .createRecord(fields = record.fields)
                .descendants()
                .filter { (it.value as? DataValue.LinkWrapper)?.value?.target?.resource in leftOut }
                .forEach { needed ->
                    diagnostics +=
                        compilationDiagnostic(
                            "authoring_only_reference",
                            "This needs something that does not go into the game.",
                            source = id,
                            location = ValueLocation.of(id, needed.path),
                        )
                }
        }
        resources.forEach { (id, record) ->
            when (val state = readiness.getValue(id)) {
                is ResourceReadiness.Blocked -> {
                    diagnostics += state.findings
                }

                is ResourceReadiness.Ready -> {
                    check(state.value.schema.catalog == snapshot.catalog.generation) {
                        "Resource readiness belongs to another captured catalog."
                    }
                    val actual =
                        snapshot.catalog.checked
                            .completeTypeOf(id, record.configuration)
                            ?.use
                            ?.named
                            ?: error("Ready resource has a pending configuration.")
                    check(actual == state.binding.actual && state.authored == record) {
                        "Resource readiness belongs to another captured value."
                    }
                }
            }
        }

        val exports = resources.associate { (id) -> id to (readiness[id] as? ResourceReadiness.Ready)?.export }
        val fingerprint =
            digest(
                buildString {
                    append("format:").append(formatRevision)
                    append("|catalog:").append(snapshot.catalog.generation.value)
                    append("|root:").append(root.value)
                    published.forEach { (id, record) ->
                        append("|resource:").append(id.value).append(':').append(AuthoringRecord.serializer.toJsonCode(record))
                        exports[id]?.let {
                            append(
                                "|export:",
                            ).append(
                                id.value,
                            ).append(':')
                                .append(
                                    skirout.editor.v1.compiled_content.CompiledExport.serializer
                                        .toJsonCode(it),
                                )
                        }
                    }
                    projectedEdges.sortedWith(compareBy({ it.source.source.value }, { it.target.source.value })).forEach { edge ->
                        append("|edge:").append(CompiledEdge.serializer.toJsonCode(edge))
                    }
                    imports.forEach { append("|import:").append(it.value) }
                },
            )
        if (diagnostics.isNotEmpty()) return ResourceGraphCompileResult.Blocked(fingerprint, diagnostics.distinctBy { it.id })
        val runtimeResources =
            resources.map { (id, record) ->
                record.compile(id, (readiness.getValue(id) as ResourceReadiness.Ready), leftOut)
            }
        val relationIds =
            projectedEdges.mapTo(linkedSetOf()) { edge ->
                edge.relation
            }
        val facts =
            RuntimeCompilationFacts(
                formatRevision = formatRevision,
                root = CompiledResourceKey(source = root, context = CompilationContext.Root),
                resources = runtimeResources,
                edges = projectedEdges,
                types =
                    snapshot.catalog.checked.runtimeDefinitions(runtimeResources.flatMap { it.storedTypes() }),
                relations =
                    snapshot.catalog.relations
                        .filter { relation -> relation.id in relationIds }
                        .map { relation ->
                            RuntimeRelationFact(
                                relation = relation.id,
                                ownsResources = relation.ownsResources,
                            )
                        },
                imports = imports,
            )
        val canonical = facts.canonicalized()
        return ResourceGraphCompileResult.Success(
            shard = ResourceGraphShard(digest = canonical.semanticDigest().value, facts = canonical),
            inputFingerprint = fingerprint,
        )
    }
}

/**
 * A shard's closure as the graph judges its links: what it owns, each owned resource's owners, the links at it, and what it
 * [imports]. The links and what it owns are without [leftOut], the resources only authors see that something in it links
 * with.
 */
private data class JudgedClosure(
    val owned: Set<ResourceId>,
    val ownersOf: Map<ResourceId, List<ResourceId>>,
    val links: List<LinkProjection>,
    val leftOut: Set<ResourceId>,
    val imports: List<ResourceId>,
)

/**
 * [root] and every resource its judged links of [ownership] reach, first end to second, read node by node from this
 * view's graph, so a broken ownership link owns nothing. A nested compilation unit is compiled as its own shard, so the
 * closure ends at its root.
 */
private fun AuthoringView.judgedClosure(
    root: ResourceId,
    ownership: Set<RelationId>,
): JudgedClosure =
    read { reads ->
        with(reads) {
            val owned = linkedSetOf(root)
            val pending = ArrayDeque(listOf(root))
            while (pending.isNotEmpty()) {
                val owner = pending.removeFirst()
                ownership.flatMap { linksAtEnd(owner, it, TraversalDirection.FORWARD) }.forEach { link ->
                    val child = link.second
                    val record = this@judgedClosure.resources[child]
                    if (record != null && !record.isCompilationUnit(child, catalog.checked) && !record.isAuthoringOnly(catalog.checked) &&
                        owned.add(child)
                    ) {
                        pending += child
                    }
                }
            }
            val links = owned.flatMap { judgedLinksAt(it) }.distinct().sortedByKeyOnce(::projectionKey)
            val leftOut =
                links.flatMapTo(linkedSetOf()) { listOf(it.first, it.second) }.apply {
                    removeAll { this@judgedClosure.resources[it]?.isAuthoringOnly(catalog.checked) != true }
                }
            JudgedClosure(
                owned,
                owned.associateWith { child ->
                    ownership.flatMap { linksAtEnd(child, it, TraversalDirection.REVERSE) }.map { it.first }.distinct()
                },
                links.filter { it.first !in leftOut && it.second !in leftOut },
                leftOut,
                if (resources[root]?.configuration?.definition ==
                    BookDefinition.id
                ) {
                    reads.read(ImportedBooks(root)).sortedBy { it.value }
                } else {
                    emptyList()
                },
            )
        }
    }

/** Whether this record is a complete compilation unit, which the resource graph producer compiles as a root. */
internal fun AuthoringRecord.isCompilationUnit(
    owner: ResourceId,
    catalog: CheckedCatalog,
): Boolean {
    val type = catalog.completeTypeOf(owner, configuration) ?: return false
    return catalog.isNominalSubtype(checkNotNull(type.use.named).definition, CompilationUnitDefinition.id)
}

/** Whether this record is only for the people who author, so the game never gets it. */
internal fun AuthoringRecord.isAuthoringOnly(catalog: CheckedCatalog): Boolean =
    catalog.isNominalSubtype(configuration.definition, AuthoringOnlyDefinition.id)

/** This record without the list and set items that are a link to one of [resources]. */
private fun AuthoringRecord.withoutItemsNaming(resources: Set<ResourceId>): AuthoringRecord =
    if (resources.isEmpty()) this else copy(fields = fields.map { it.copy(value = it.value.withoutItemsNaming(resources)) })

private fun DataValue.withoutItemsNaming(resources: Set<ResourceId>): DataValue {
    fun List<ListItem>.kept() =
        filterNot { it.value.linkedResource() in resources }.map { it.copy(value = it.value.withoutItemsNaming(resources)) }
    return when (this) {
        is DataValue.NamedWrapper -> {
            DataValue.createNamed(actualType = value.actualType, payload = value.payload.withoutItemsNaming(resources))
        }

        is DataValue.RecordWrapper -> {
            DataValue.createRecord(fields = value.fields.map { it.copy(value = it.value.withoutItemsNaming(resources)) })
        }

        is DataValue.ListValueWrapper -> {
            DataValue.createListValue(items = value.items.kept())
        }

        is DataValue.SetValueWrapper -> {
            DataValue.createSetValue(items = value.items.kept())
        }

        is DataValue.MapValueWrapper -> {
            DataValue.createMapValue(rows = value.rows.map { it.copy(value = it.value.withoutItemsNaming(resources)) })
        }

        else -> {
            this
        }
    }
}

/** The resource this value links to when it is a link. */
private tailrec fun DataValue.linkedResource(): ResourceId? =
    when (this) {
        is DataValue.LinkWrapper -> value.target?.resource
        is DataValue.NamedWrapper -> value.payload.linkedResource()
        else -> null
    }

context(snapshot: AuthoringView)
private fun AuthoringRecord.compile(
    id: ResourceId,
    readiness: ResourceReadiness.Ready,
    leftOut: Set<ResourceId>,
): CompiledResource {
    // An artifact never holds a field key: the resource's actual type and every actual type and held type inside are expanded.
    val checked = snapshot.catalog.checked
    val actual = checkNotNull(checked.completeTypeOf(id, configuration)?.use?.named) { "A ready resource has a complete type." }
    val binding = readiness.binding
    return CompiledResource(
        key = CompiledResourceKey(source = id, context = CompilationContext.Root),
        actualType = actual,
        bindingProvider = binding.provider,
        bindingSignature = binding.signature,
        value =
            (
                readiness.value.value
                    .withoutItemsNaming(leftOut)
                    .mapTypeUses(checked::expand) as DataValue.NamedWrapper
            ).value,
        export = readiness.export,
    )
}

private fun digest(value: String): ContentDigest = ContentDigest(value.sha256Hex())

internal fun compilationDiagnostic(
    code: String,
    message: String,
    severity: DiagnosticSeverity = DiagnosticSeverity.ERROR,
    source: ResourceId? = null,
    target: ResourceId? = null,
    location: ValueLocation? =
        source?.let {
            ValueLocation.of(it)
        },
): Diagnostic =
    Diagnostic(
        id = DiagnosticId(value = "publication:compiler:${location?.let(ValueLocation.serializer::toJsonCode)}:${target?.value}:$code"),
        origin = RuleOrigin(owner = PUBLICATION_DIAGNOSTIC_TYPE, ordinal = 0),
        code = code,
        message = message,
        severity = severity,
        primary = location,
        related = target?.let { listOf(ValueLocation.of(it)) }.orEmpty(),
    )
