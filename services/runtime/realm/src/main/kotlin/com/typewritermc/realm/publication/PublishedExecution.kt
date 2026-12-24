package com.typewritermc.realm.publication

import com.typewritermc.engine.RESOURCE_GRAPH_FORMAT_REVISION
import com.typewritermc.engine.RESOURCE_GRAPH_MEDIA_TYPE
import com.typewritermc.engine.RESOURCE_GRAPH_PROJECTION
import com.typewritermc.engine.decodeResourceGraphShard
import com.typewritermc.formula.execution.ExecutionRecords
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.BlobEndpoint
import com.typewritermc.services.libs.filetransfer.blob.DigestAlgorithm
import com.typewritermc.services.libs.filetransfer.blob.requireValue
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.contentTypesOf
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import skirout.editor.v1.compiled_content.PublishedContent
import skirout.editor.v1.compiled_content.RuntimeCompilationFacts
import skirout.editor.v1.type_catalog.PublicationId

/** Loads verified immutable artifacts once per selection. A draft can never supply an executable formula. */
internal class PublishedExecution(
    private val results: PublicationResults,
    private val blobs: BlobEndpoint,
) {
    private val loading = Mutex()

    private data class Loaded(
        val publication: String,
        val bindings: NativeBindingRegistry,
        val execution: ExecutionValues,
    )

    private var loaded: Loaded? = null
    private var released: Pair<PublicationId, List<RuntimeCompilationFacts>>? = null

    /** What [content] released, verified against its digests and read once per publication. */
    suspend fun facts(content: PublishedContent): List<RuntimeCompilationFacts> = loading.withLock { read(content) }

    private suspend fun read(content: PublishedContent): List<RuntimeCompilationFacts> {
        released?.let { (publication, facts) -> if (publication == content.publication) return facts }
        return content.outputs
            .map { output ->
                val reference = output.reference
                require(reference.root.projection == RESOURCE_GRAPH_PROJECTION && reference.mediaType == RESOURCE_GRAPH_MEDIA_TYPE)
                val digest = ArtifactDigest(DigestAlgorithm.SHA_256, output.blob.digest)
                val payload = blobs.fetch(digest).requireValue()
                require(payload.size.toLong() == output.blob.size && ArtifactDigest.sha256(payload) == digest)
                val shard = payload.decodeResourceGraphShard()
                require(shard.digest == reference.semanticDigest && shard.facts.root.source == reference.root.resource)
                require(
                    shard.facts.formatRevision == reference.formatRevision &&
                        reference.formatRevision == RESOURCE_GRAPH_FORMAT_REVISION,
                )
                shard.facts
            }.also { released = content.publication to it }
    }

    suspend fun load(
        publication: String,
        lease: AuthoringCatalogLease,
    ): ExecutionValues =
        loading.withLock {
            loaded?.let { cached ->
                if (cached.publication == publication && cached.bindings === lease.nativeBindings) return@withLock cached.execution
            }
            val selected = checkNotNull(results.selected())
            check(selected.publication.value == publication) { "Publication changed during evaluation" }
            val facts = read(selected)
            val types = facts.flatMap { it.types }.filter { it.id.contentOwner() != null }.distinct()
            val catalog = if (types.isEmpty()) lease.checked else lease.checked.withContent(contentTypesOf(types))
            val bindings = if (types.isEmpty()) lease.nativeBindings else lease.nativeBindings.over(catalog)
            val content =
                ExecutionRecords(facts.flatMap { it.resources }.distinct(), types, facts.flatMap { it.edges }.distinct(), lease.relations)
            ExecutionValues(
                content.records,
                content.exports,
                catalog,
                bindings,
                lease.extensions.functions,
                lease.formulaTypeNames,
                lease.formulaExtensions,
                owners = content.rootOwners,
            ).also {
                loaded =
                    Loaded(publication, lease.nativeBindings, it)
            }
        }
}
