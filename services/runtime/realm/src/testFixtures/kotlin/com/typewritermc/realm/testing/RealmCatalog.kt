package com.typewritermc.realm.testing

import com.typewritermc.discovery.CatalogAssemblyContext
import com.typewritermc.discovery.CatalogContributions
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.discovery.GeneratedProviderLoader
import com.typewritermc.discovery.OwnedConfiguration
import com.typewritermc.discovery.OwnedDynamic
import com.typewritermc.discovery.OwnedTypeDeclaration
import com.typewritermc.discovery.ProviderOrigin
import com.typewritermc.discovery.assemble
import com.typewritermc.engine.pages.StaticPage
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.COMMON_SOURCE_PART
import com.typewritermc.library.Book
import com.typewritermc.operations.OperationDeclaration
import com.typewritermc.presentation.DefaultPresentationRuntime
import com.typewritermc.presentation.PresentationRuntime
import com.typewritermc.realm.catalog.RealmCatalogIncarnation
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.realm.catalog.RealmCatalogStore
import com.typewritermc.types.qualified
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.RuleOrigin
import skirout.editor.v1.type_catalog.TypeDefinitionId
import java.nio.file.Path
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.reflect.KClass

/**
 * What a test Realm loads: the [realm] artifacts it loads itself, the extension [artifacts], and test only
 * [declarations], [operations], [configurations] and [dynamics] added with the first loaded declaration's origin before
 * assembly, as an extension's own registrations are, and the dynamics [without] says left out.
 */
data class RealmCatalog(
    val realm: List<GeneratedProviderArtifact> = listOf(typewriterApi),
    val artifacts: List<GeneratedProviderArtifact> = emptyList(),
    val declarations: (CatalogContributions) -> List<OwnedTypeDeclaration> = { emptyList() },
    val operations: (ProviderOrigin) -> List<OperationDeclaration> = { emptyList() },
    val configurations: (ProviderOrigin) -> List<OwnedConfiguration> = { emptyList() },
    val dynamics: List<DynamicProvider> = emptyList(),
    val without: Set<KClass<out DynamicProvider>> = emptySet(),
    val uses: Map<String, com.typewritermc.configurations.ConfigurationSlot> = emptyMap(),
) : FixtureCatalog {
    override fun activate(generation: String): ActiveCatalog =
        ActiveCatalog(CountedCatalogLease(AssembledCatalogs.lease(this, generation), AtomicInteger(1)))

    /** The catalog discovery assembles from these artifacts, as Realm activation does. */
    fun incarnation(generation: String): RealmCatalogIncarnation {
        val deployment =
            GeneratedProviderLoader().load(
                realm + artifacts,
                DeploymentFacts(),
                DiscoveryDomains.Realm,
                runtimeServices = mapOf(PresentationRuntime::class.java to DefaultPresentationRuntime()),
            )
        val loaded = deployment.providers.contributions
        val origin = loaded.declarations.first().origin
        val contributions =
            loaded.copy(
                declarations = loaded.declarations + declarations(loaded),
                operations = loaded.operations + operations(origin),
                configurations = loaded.configurations + configurations(origin),
                configurationUses =
                    loaded.configurationUses +
                        uses.map { (id, use) ->
                            com.typewritermc.discovery.OwnedConfigurationUse(
                                origin.copy(owner = origin.owner.copy(localIdentity = id)),
                                use,
                            )
                        },
                dynamics =
                    loaded.dynamics.filterNot { owned -> without.any { it.java.name == owned.provider.javaClass.name } } +
                        dynamics.mapIndexed { index, provider ->
                            OwnedDynamic(
                                origin,
                                RuleOrigin(owner = TypeDefinitionId.qualified("test-dynamic", "provider-$index"), ordinal = 0),
                                provider,
                            )
                        },
            )
        val assembly = contributions.assemble(CatalogAssemblyContext(CatalogGeneration(value = generation)))
        check(assembly.operations.failures.isEmpty()) { assembly.operations.failures.joinToString { it.cause.stackTraceToString() } }
        return RealmCatalogIncarnation(assembly, deployment)
    }

    companion object {
        /** The typewriter API artifact, which declares the core types. */
        val typewriterApi = GeneratedProviderArtifact(ArtifactId("typewriter"), Book::class.codeSource())

        /** The engine core artifact, which declares the core pages. */
        val engineCore = GeneratedProviderArtifact(ArtifactId("engine-core"), StaticPage::class.codeSource())

        /** The extension artifact [id] whose classes include [type], loaded the way Realm loads extensions. */
        fun extension(
            id: String,
            type: KClass<*>,
        ) = GeneratedProviderArtifact(ArtifactId(id), type.codeSource(), acceptedSourceParts = setOf(COMMON_SOURCE_PART))
    }
}

/**
 * The catalogs that tests activated last. Assembling one takes longer than most tests do, and nothing changes it after that,
 * so every realm on the same catalog and generation reads the same one. One that is pushed out closes with its last lease.
 */
private object AssembledCatalogs {
    private const val KEPT = 8

    private val stores = LinkedHashMap<Pair<RealmCatalog, String>, RealmCatalogStore>(KEPT, 0.75f, true)

    @Synchronized
    fun lease(
        catalog: RealmCatalog,
        generation: String,
    ): RealmCatalogLease {
        val store = stores.getOrPut(catalog to generation) { RealmCatalogStore().apply { replace(catalog.incarnation(generation)) } }
        return store.captureCurrent().also { if (stores.size > KEPT) stores.pollFirstEntry().value.close() }
    }
}

private fun KClass<*>.codeSource(): Path =
    Path.of(
        java.protectionDomain.codeSource.location
            .toURI(),
    )

/** A lease on a Realm's catalog that counts how many of its retains are still open, so a test can see one leak. */
internal class CountedCatalogLease(
    private val delegate: RealmCatalogLease,
    private val open: AtomicInteger,
) : RealmCatalogLease by delegate {
    private val closed = AtomicBoolean(false)

    /** How many leases of this catalog are open now. */
    val openCount: Int get() = open.get()

    override fun retain(): RealmCatalogLease = CountedCatalogLease(delegate.retain() as RealmCatalogLease, open.apply { incrementAndGet() })

    override fun close() {
        if (closed.compareAndSet(false, true)) open.decrementAndGet()
        delegate.close()
    }
}
