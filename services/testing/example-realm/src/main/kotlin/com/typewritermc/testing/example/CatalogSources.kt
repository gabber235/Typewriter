package com.typewritermc.testing.example

import com.typewritermc.discovery.GENERATED_PROVIDER_INDEX_PATH
import com.typewritermc.discovery.GeneratedProviderIndex
import com.typewritermc.imprint.EngineManifest
import com.typewritermc.imprint.ExtensionManifest
import com.typewritermc.imprint.ImprintManifest
import com.typewritermc.imprint.RealmManifest
import com.typewritermc.imprint.archive.ImprintArchive
import com.typewritermc.realm.testing.RealmCatalog
import skirout.editor.v1.catalog.EditorCatalog
import java.nio.file.Path

/** What kind of artifact brings a part of the catalog. */
enum class SourceKind { REALM, ENGINE, EXTENSION }

/** One module that declares types or presentations, such as the engine core that every engine bundles. */
data class CatalogSource(
    val id: String,
    val kind: SourceKind,
)

/**
 * Which of the [sources] declares each type and each presentation of a catalog, as an index into them, in the order of
 * the catalog itself.
 *
 * The published catalog names the artifact a declaration arrived in. An engine arrives with the engine core and its
 * capabilities inside of it, so this reads from the artifacts which of those modules declares what.
 */
data class CatalogSources(
    val sources: List<CatalogSource>,
    val types: List<Int>,
    val presentations: List<Int>,
) {
    /** These as JSON, for an example to embed. Ids of artifacts hold no quotes, so nothing in it needs escaping. */
    fun toJson(): String {
        val named = sources.joinToString(",") { """{"id":"${it.id}","kind":"${it.kind.name.lowercase()}"}""" }
        return """{"sources":[$named],"types":[${types.joinToString(",")}],"presentations":[${presentations.joinToString(",")}]}"""
    }
}

/** Reads who declares each part of [published], the catalog that [catalog] assembled from the packed [artifacts]. */
fun catalogSources(
    artifacts: List<Path>,
    catalog: RealmCatalog,
    published: EditorCatalog,
): CatalogSources {
    val packed = artifacts.map(::PackedArtifact)
    val byId = packed.associateBy { it.manifest.id.value }
    val realm = packed.single { it.manifest is RealmManifest }

    fun declaredBy(
        artifact: String,
        provider: String,
    ): CatalogSource {
        // What the SDK itself defines has no provider and names the SDK, which the Realm is built on.
        val carrier = byId[artifact] ?: realm
        val module = carrier.modules[provider] ?: artifact
        return if (carrier === realm || module in realm.modules.values) {
            CatalogSource(realm.manifest.id.value, SourceKind.REALM)
        } else {
            CatalogSource(module, carrier.manifest.kind)
        }
    }

    val origins = catalog.typeOrigins()
    val types =
        published.types.map { type ->
            val origin = origins[type.definition.id]
            if (origin == null) declaredBy(type.extension, "") else declaredBy(origin.artifact.value, origin.owner.localIdentity)
        }
    val presentations = published.presentations.map { declaredBy(it.owner.source.source.value, it.owner.localIdentity) }
    val sources = (types + presentations).distinct().sortedWith(compareBy({ it.kind }, { it.id }))
    return CatalogSources(sources, types.map(sources::indexOf), presentations.map(sources::indexOf))
}

private class PackedArtifact(
    path: Path,
) {
    val manifest: ImprintManifest = ImprintArchive.require(path)

    /** The module that declares each generated provider in this artifact, by the class of the provider. */
    val modules: Map<String, String> =
        ImprintArchive
            .readEntries(path, GENERATED_PROVIDER_INDEX_PATH)
            .flatMap { GeneratedProviderIndex.parse(it.decodeToString()) }
            .associate { it.providerClass to it.artifact }
}

private val ImprintManifest.kind: SourceKind
    get() =
        when (this) {
            is RealmManifest -> SourceKind.REALM
            is EngineManifest -> SourceKind.ENGINE
            is ExtensionManifest -> SourceKind.EXTENSION
            else -> error("$id is not an artifact a Realm loads a catalog from.")
        }
