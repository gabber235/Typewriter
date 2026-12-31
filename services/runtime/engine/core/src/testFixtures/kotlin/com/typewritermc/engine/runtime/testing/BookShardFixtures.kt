package com.typewritermc.engine.runtime.testing

import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.discovery.CatalogAssembly
import com.typewritermc.discovery.CatalogAssemblyContext
import com.typewritermc.discovery.assemble
import com.typewritermc.engine.RESOURCE_GRAPH_FORMAT_REVISION
import com.typewritermc.engine.Root
import com.typewritermc.engine.runtime.AdmittedPublication
import com.typewritermc.engine.runtime.ContentSupport
import com.typewritermc.engine.runtime.EXECUTION_CATALOG_KINDS
import com.typewritermc.engine.runtime.ResourceGraphContentGateway
import com.typewritermc.engine.runtime.storedTypes
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.compiled
import com.typewritermc.engine.values.testing.coreContributions
import com.typewritermc.formula.CONTENT_REFERENCES_RELATION_ID
import com.typewritermc.library.BOOK_PAGES_RELATION_ID
import com.typewritermc.library.BookExclusions
import com.typewritermc.library.BookImports
import com.typewritermc.library.PAGE_ELEMENTS_RELATION_ID
import com.typewritermc.testkit.sharedBySuites
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.runtimeDefinitions
import com.typewritermc.types.ownsResources
import com.typewritermc.types.relation
import com.typewritermc.types.toSkir
import skirout.editor.v1.compiled_content.CompilationContext
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.CompiledEdgeOrigin
import skirout.editor.v1.compiled_content.CompiledResourceKey
import skirout.editor.v1.compiled_content.RuntimeCompilationFacts
import skirout.editor.v1.compiled_content.RuntimeRelationFact
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ValuePath

// Books published for an engine that has the fixture events, and an engine without them that receives the same content,
// as the panel engine receives what is compiled for a server.

/** The shard of the compilation unit [resources] start with, holding [edges], as the realm compiles it. */
fun shard(
    vararg resources: PublishedResource,
    edges: List<CompiledEdge> = emptyList(),
): RuntimeCompilationFacts {
    val assembly = FixtureCatalog.CORE.assembly
    val compiled = resources.map { it.compiled(assembly) }
    val used = edges.mapTo(hashSetOf()) { it.relation }
    val facts =
        RuntimeCompilationFacts(
            formatRevision = RESOURCE_GRAPH_FORMAT_REVISION,
            root = compiled.first().key,
            resources = compiled,
            edges = edges,
            types = emptyList(),
            relations =
                assembly.relations
                    .filter { it.id in used }
                    .map { RuntimeRelationFact(relation = it.id, ownsResources = it.ownsResources) },
            imports = emptyList(),
        )
    return facts.copy(types = assembly.checked.runtimeDefinitions(facts.storedTypes()))
}

/** The link by which the book [book] owns [page]. */
fun pageOf(
    book: String,
    page: String,
): CompiledEdge = edge(BOOK_PAGES_RELATION_ID, book, page, second = ValuePath.root.field("book"))

/** The link by which the page [page] owns [element]. */
fun elementOf(
    page: String,
    element: String,
): CompiledEdge = edge(PAGE_ELEMENTS_RELATION_ID, page, element, second = ValuePath.root.field("page"))

/** The link a formula in the resource [reader] stores to the resource [target] it names. */
fun reading(
    reader: String,
    target: String,
): CompiledEdge = edge(CONTENT_REFERENCES_RELATION_ID, reader, target, first = ValuePath.root.field("value"))

/** The link by which the book [importer] imports the book [imported]. */
fun importing(
    importer: String,
    imported: String,
): CompiledEdge = edge(BookImports.id.value, importer, imported, first = ValuePath.root.field("imports").field("books"))

/** The link by which the book [importer] keeps the book [excluded] out of its imports. */
fun excluding(
    importer: String,
    excluded: String,
): CompiledEdge = edge(BookExclusions.id.value, importer, excluded, first = ValuePath.root.field("imports").field("excludedBooks"))

private fun edge(
    relation: String,
    source: String,
    target: String,
    first: ValuePath? = null,
    second: ValuePath? = null,
): CompiledEdge {
    fun key(id: String) = CompiledResourceKey(source = ResourceId(id).toSkir(), context = CompilationContext.Root)
    return CompiledEdge(
        source = key(source),
        target = key(target),
        origin =
            CompiledEdgeOrigin.createRelation(
                relation = RelationId(value = relation),
                firstLocation = first,
                secondLocation = second,
                inlet = null,
            ),
    )
}

private val withoutFixtureEvents: CatalogAssembly by sharedBySuites {
    coreContributions(EXECUTION_CATALOG_KINDS).assemble(CatalogAssemblyContext(CatalogGeneration(value = "without fixture events")))
}

/** The content gateway of an engine that has the core but not the fixture events. */
fun gatewayWithoutFixtureEvents(
    support: ContentSupport,
    applied: (AdmittedPublication) -> Unit = {},
): ResourceGraphContentGateway =
    ResourceGraphContentGateway(
        withoutFixtureEvents.checked,
        withoutFixtureEvents.bindings,
        withoutFixtureEvents.relations,
        support,
        applied,
    )
