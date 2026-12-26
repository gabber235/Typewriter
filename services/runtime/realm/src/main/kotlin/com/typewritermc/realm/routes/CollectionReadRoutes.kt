package com.typewritermc.realm.routes

import com.typewritermc.capability.RealmCapabilityPermissionDeniedException
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.collectionRead
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.SearchQuery
import com.typewritermc.realm.collection.readLinkTargets
import com.typewritermc.realm.collection.readProjectedCollection
import com.typewritermc.realm.collection.readReported
import com.typewritermc.realm.operation.OperationCatalogChanged
import com.typewritermc.realm.operation.OperationResolutionFailure
import com.typewritermc.realm.operation.StaleOperationObservation
import com.typewritermc.realm.operation.acceptedCandidates
import com.typewritermc.realm.operation.observe
import com.typewritermc.realm.search.ResourceSearch
import com.typewritermc.realm.search.rankedResources
import com.typewritermc.realm.search.searchResources
import com.typewritermc.services.libs.communicator.router.CommunicatorRoutesBuilder
import com.typewritermc.types.ResourceIdDefinition
import com.typewritermc.types.named
import com.typewritermc.types.requireValid
import com.typewritermc.types.use
import skirout.editor.v1.authoring.AuthoringDiagnostic
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.collection.CollectionReadRange
import skirout.editor.v1.collection.CollectionReadRow
import skirout.editor.v1.collection.CollectionReadRows
import skirout.editor.v1.collection.CollectionReadSource
import skirout.editor.v1.collection.LinkTargetCollection
import skirout.editor.v1.collection.OperationCandidateCollection
import skirout.editor.v1.collection.ProjectedCollection
import skirout.editor.v1.collection.ReadCollectionRequest
import skirout.editor.v1.collection.ReadCollectionResponse
import skirout.editor.v1.collection.ResourceCollection
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId

/** Answers ranges of a collection from the caller's working observation. */
internal class CollectionReadRoutes(
    private val views: AuthoringViewStore,
    private val address: RealmRouteScope,
) {
    fun register(builder: CommunicatorRoutesBuilder) =
        with(builder) {
            unary(address.collectionRead) { call -> read(call.request) }
        }

    private fun read(request: ReadCollectionRequest): ReadCollectionResponse =
        try {
            require(request.range.limit in 1..MAX_ROWS) { "A read asks for between 1 and $MAX_ROWS rows." }
            val among = request.among?.asked()
            views.observe(request.generation, request.context.decodeWorkingContext()) { view ->
                val source = request.source
                if (source is CollectionReadSource.ReportedWrapper) {
                    require(among == null) { "Reported values are no resources, so a read cannot name resources among them." }
                    ReadCollectionResponse.ReportedWrapper(
                        view.readReported(source.value, request.search, request.range.from, request.range.limit),
                    )
                } else {
                    ReadCollectionResponse.RowsWrapper(view.rows(source, request.search, request.range, among))
                }
            }
        } catch (stale: StaleOperationObservation) {
            ReadCollectionResponse.createStaleObservationError(actual = AuthoringObservationId(value = stale.actual))
        } catch (stale: OperationCatalogChanged) {
            ReadCollectionResponse.createCatalogChangedError(actualGeneration = stale.actual)
        } catch (failed: OperationResolutionFailure) {
            val message = failed.cause?.message ?: "The operation could not offer its candidates."
            if (failed.cause is RealmCapabilityPermissionDeniedException) {
                ReadCollectionResponse.createPermissionDeniedError(diagnostics = listOf(readDiagnostic("permission_denied", message)))
            } else {
                refused("resolution_failed", message)
            }
        } catch (invalid: IllegalArgumentException) {
            refused("invalid_read", invalid.message ?: "The read is invalid.")
        }
}

private fun refused(
    code: String,
    message: String,
) = ReadCollectionResponse.createInvalidError(diagnostics = listOf(readDiagnostic(code, message)))

private fun readDiagnostic(
    code: String,
    message: String,
) = AuthoringDiagnostic(code = code, message = message, resource = null, path = null)

private fun AuthoringView.rows(
    source: CollectionReadSource,
    search: String,
    range: CollectionReadRange,
    among: Set<ResourceId>?,
): CollectionReadRows =
    when (source) {
        is CollectionReadSource.ResourcesWrapper -> resourceRows(source.value, search, range, among)
        is CollectionReadSource.LinkTargetsWrapper -> linkTargetRows(source.value, search, range, among)
        is CollectionReadSource.OperationCandidatesWrapper -> candidateRows(source.value, search, range, among)
        is CollectionReadSource.ProjectedWrapper -> projectedRows(source.value, search, range, among)
        is CollectionReadSource.ReportedWrapper -> throw IllegalArgumentException("The source of the read lists no resources.")
        is CollectionReadSource.Unknown -> throw IllegalArgumentException("The source of the read is unknown.")
    }

private fun AuthoringView.resourceRows(
    source: ResourceCollection,
    search: String,
    range: CollectionReadRange,
    among: Set<ResourceId>?,
): CollectionReadRows {
    val found =
        searchResources(
            ResourceSearch(
                query = search,
                contexts = source.contexts.mapTo(linkedSetOf()) { it.requireValid() },
                roots = source.roots.mapTo(linkedSetOf()) { it.requireValid() },
                target = source.target?.requireValid(),
                among = among,
                from = range.from,
                limit = range.limit,
            ),
        )
    return CollectionReadRows(rows = found.hits.map { it.resource.toRow() }, total = found.total)
}

private fun AuthoringView.linkTargetRows(
    source: LinkTargetCollection,
    search: String,
    range: CollectionReadRange,
    among: Set<ResourceId>?,
): CollectionReadRows {
    val found = readLinkTargets(source, search, range.from, range.limit, among)
    return CollectionReadRows(rows = found.targets.map { it.toRow() }, total = found.total)
}

private fun AuthoringView.projectedRows(
    source: ProjectedCollection,
    search: String,
    range: CollectionReadRange,
    among: Set<ResourceId>?,
): CollectionReadRows {
    val found = readProjectedCollection(source, search, range.from, range.limit, among)
    return CollectionReadRows(rows = found.rows.map { CollectionReadRow(key = it.key, resource = it.resource) }, total = found.total)
}

/** Ranks, counts and ranges only what the operation accepts. Without search text the candidates follow their name. */
private fun AuthoringView.candidateRows(
    source: OperationCandidateCollection,
    search: String,
    range: CollectionReadRange,
    among: Set<ResourceId>?,
): CollectionReadRows {
    require(source.invocation.catalog == catalog.generation) { "The operation selection was made in another catalog." }
    val offered = acceptedCandidates(source.capability, source.invocation.decodeInvocation())
    val accepted = if (among == null) offered else offered intersect among
    if (SearchQuery.of(search) != null) {
        val found = rankedResources(search, range.from, range.limit, among = accepted)
        return CollectionReadRows(rows = found.hits.map { it.resource.toRow() }, total = found.total)
    }
    require(range.from >= 0) { "A search range cannot start before the first match." }
    val texts = searchTexts
    val ordered = accepted.sortedWith(compareBy<ResourceId, String?>(nullsLast()) { texts.getValue(it).name }.thenBy { it.value })
    return CollectionReadRows(
        rows = ordered.drop(range.from).take(range.limit).map { it.toRow() },
        total = ordered.size,
    )
}

/** The row of a collection that lists resources themselves, whose key is the resource ID. */
private fun ResourceId.toRow() =
    CollectionReadRow(key = DataValue.named(ResourceIdDefinition.use, DataValue.StringValueWrapper(value)), resource = null)

/** The resources a caller asks about by ID, checked. */
private fun List<ResourceId>.asked(): Set<ResourceId> {
    require(size <= MAX_AMONG) { "A read asks about at most $MAX_AMONG resources by ID." }
    return mapTo(linkedSetOf()) { it.requireValid() }
}

private const val MAX_ROWS = 200
private const val MAX_AMONG = 200
