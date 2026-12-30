package com.typewritermc.realm.publication

import com.typewritermc.engine.CompiledArtifact
import com.typewritermc.engine.RESOURCE_GRAPH_FORMAT_REVISION
import com.typewritermc.engine.RESOURCE_GRAPH_MEDIA_TYPE
import com.typewritermc.engine.RESOURCE_GRAPH_PROJECTION
import com.typewritermc.engine.decodeResourceGraphShard
import com.typewritermc.formula.chain.PublishedOutputs
import com.typewritermc.formula.execution.ExecutionRecords
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.BlobEndpoint
import com.typewritermc.services.libs.filetransfer.blob.BlobResult
import com.typewritermc.services.libs.filetransfer.blob.DigestAlgorithm
import com.typewritermc.services.libs.filetransfer.blob.requireValue
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.contentTypesOf
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import skirout.editor.v1.compiled_content.PublishedContent
import skirout.editor.v1.compiled_content.PublishedOutput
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

    /**
     * What [content] released, verified against its digests. An output whose bytes are missing is read from [compiled] when
     * that has the same bytes, and left out otherwise, because a review must work without them for a release to replace them.
     */
    suspend fun facts(
        content: PublishedContent,
        compiled: List<CompiledArtifact>,
    ): List<RuntimeCompilationFacts> =
        loading.withLock {
            content.outputs.zip(read(content)).mapNotNull { (output, facts) ->
                facts ?: compiled
                    .firstOrNull { it.root == output.reference.root && ArtifactDigest.sha256(it.payload) == output.digest() }
                    ?.let { output.verified(it.payload) }
            }
        }

    /** The facts of each output of [content], or null where its bytes are missing. Read once per publication when none are. */
    private suspend fun read(content: PublishedContent): List<RuntimeCompilationFacts?> {
        released?.let { (publication, facts) -> if (publication == content.publication) return facts }
        val facts =
            content.outputs.map { output ->
                when (val stored = blobs.fetch(output.digest())) {
                    BlobResult.NotFound -> null
                    else -> output.verified(stored.requireValue())
                }
            }
        if (null !in facts) released = content.publication to facts.filterNotNull()
        return facts
    }

    private fun PublishedOutput.digest() = ArtifactDigest(DigestAlgorithm.SHA_256, blob.digest)

    private fun PublishedOutput.verified(payload: ByteArray): RuntimeCompilationFacts {
        require(reference.root.projection == RESOURCE_GRAPH_PROJECTION && reference.mediaType == RESOURCE_GRAPH_MEDIA_TYPE)
        require(payload.size.toLong() == blob.size && ArtifactDigest.sha256(payload) == digest())
        val shard = payload.decodeResourceGraphShard()
        require(shard.digest == reference.semanticDigest && shard.facts.root.source == reference.root.resource)
        require(shard.facts.formatRevision == reference.formatRevision && reference.formatRevision == RESOURCE_GRAPH_FORMAT_REVISION)
        return shard.facts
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
            val facts = read(selected).map { checkNotNull(it) { "Blob is absent" } }
            val types = facts.flatMap { it.types }.filter { it.id.contentOwner() != null }.distinct()
            val catalog = if (types.isEmpty()) lease.checked else lease.checked.withContent(contentTypesOf(types))
            val bindings = if (types.isEmpty()) lease.nativeBindings else lease.nativeBindings.over(catalog)
            val resources = facts.flatMap { it.resources }.distinct()
            val edges = facts.flatMap { it.edges }.distinct()
            val content =
                ExecutionRecords(resources, types, edges, lease.relations, catalog, facts.associate { it.root.source to it.imports })
            ExecutionValues(
                content.records,
                content.exports,
                catalog,
                bindings,
                lease.extensions.functions,
                lease.formulaTypeNames,
                lease.formulaExtensions,
                owners = content.rootOwners,
                outputs = PublishedOutputs.of(resources, edges, lease.extensions.chains, catalog),
                literals = lease.extensions.literals,
                copies = content.copies,
            ).also {
                loaded =
                    Loaded(publication, lease.nativeBindings, it)
            }
        }
}
