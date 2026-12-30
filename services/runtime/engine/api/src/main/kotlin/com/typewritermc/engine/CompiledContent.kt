package com.typewritermc.engine

import com.typewritermc.authoring.descendants
import com.typewritermc.events.VARIABLE_ROW
import com.typewritermc.library.BOOK_IN_USE
import com.typewritermc.library.Book
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.ReusableDefinition
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.field
import com.typewritermc.types.use
import kotlinx.serialization.Serializable
import skirout.editor.v1.compilation_root.CompilationProjectionId
import skirout.editor.v1.compiled_content.CompilationContext
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.compiled_content.CompiledResource
import skirout.editor.v1.compiled_content.InstancePath
import skirout.editor.v1.compiled_content.ResourceGraphShard
import skirout.editor.v1.diagnostic.Diagnostic
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse

const val RESOURCE_GRAPH_FORMAT_REVISION = 1

/** The single compiled format for authored resource graphs, shared by the Realm producer and engine consumers. */
val RESOURCE_GRAPH_PROJECTION = CompilationProjectionId(value = "typewriter.resource-graph")

/** Names the serialized resource graph shard format. */
const val RESOURCE_GRAPH_MEDIA_TYPE = "application/vnd.typewriter.resource-graph+json"

/** The root occurrence of an authored resource, which has no instance path segments. */
val InstancePath.Companion.Root: InstancePath get() = ROOT_INSTANCE_PATH

/** The context of resources compiled at their root occurrence. */
val CompilationContext.Companion.Root: CompilationContext get() = ROOT_COMPILATION_CONTEXT

private val ROOT_INSTANCE_PATH = InstancePath(segments = emptyList())

private val ROOT_COMPILATION_CONTEXT = CompilationContext(instancePath = ROOT_INSTANCE_PATH)

/** The compiled value of this resource as the named data value native bindings decode. */
val CompiledResource.dataValue: DataValue get() = DataValue.NamedWrapper(value)

/** Every type this resource and the values inside it are stored with, and the type of what it keeps when it is a variable. */
fun CompiledResource.storedTypes(): List<TypeUse> =
    dataValue
        .descendants()
        .mapNotNull { located -> (located.value as? DataValue.NamedWrapper)?.actualType?.use }
        .plus(listOfNotNull(rowType()))
        .plus(listOfNotNull(if (isReusableBook) TypeDefinitionId.derived(key.source, BOOK_IN_USE).use() else null))
        .plus(actualType.use)
        .toList()

/** The type of each thing this keeps, or null when it keeps nothing, as for what the game gives. */
private fun CompiledResource.rowType(): TypeUse? =
    (export as? CompiledExport.StoredWrapper)?.takeUnless { it.value.given }?.let {
        TypeDefinitionId
            .derived(
                key.source,
                VARIABLE_ROW,
            ).use()
    }

/** Whether this is a book that only runs where another book uses it, whose name is then a type. */
private val CompiledResource.isReusableBook: Boolean
    get() {
        if (actualType.definition != BookDefinition.id) return false
        val reuse = (value.payload as? DataValue.RecordWrapper)?.value?.field(Book::reuse.name) as? DataValue.NamedWrapper
        return reuse?.value?.actualType?.definition == ReusableDefinition.id
    }

/**
 * Identifies compiled content using 64 lowercase SHA256 hexadecimal characters.
 *
 * Compiled semantic identities and serialized blob digests use the same shape but may represent different bytes.
 * Consult the containing pointer before fetching content.
 */
@JvmInline
@Serializable
value class ContentDigest(
    val value: String,
) {
    init {
        requireContentDigest(value)
    }
}

/** Requires the 64 lowercase SHA256 hexadecimal characters of a content digest. */
internal fun requireContentDigest(value: String) {
    require(CONTENT_DIGEST.matches(value)) { "Content digests must be lowercase SHA256 values." }
}

private val CONTENT_DIGEST = Regex("[0-9a-f]{64}")

/** The semantic digest of the facts of this shard. */
val ResourceGraphShard.semanticDigest: ContentDigest get() = ContentDigest(digest)

/**
 * Returns a reusable shard or diagnostics that block publication of that compilation unit.
 *
 * Blocked output retains its input fingerprint so the coordinator can track which authoring state failed.
 */
sealed interface ResourceGraphCompileResult {
    /** A complete shard that may be reused or included in a publication. */
    data class Success(
        val shard: ResourceGraphShard,
        val inputFingerprint: ContentDigest,
    ) : ResourceGraphCompileResult

    /** A compilation unit that produced no publishable shard and retains the input state behind its diagnostics. */
    data class Blocked(
        val inputFingerprint: ContentDigest,
        val diagnostics: List<Diagnostic>,
    ) : ResourceGraphCompileResult
}
