package com.typewritermc.discovery

import com.typewritermc.capability.RealmCapabilityProvider
import com.typewritermc.events.EnginePartProvider
import com.typewritermc.formula.GeneratedDynamicProvider
import com.typewritermc.formula.GeneratedFormulaProvider
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ContributionName
import com.typewritermc.imprint.ContributionSourceId
import com.typewritermc.imprint.ProducerId
import com.typewritermc.presentation.requireValid
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.qualified
import com.typewritermc.types.requireValid
import skirout.editor.v1.type_catalog.DeclarationOwner
import skirout.editor.v1.type_catalog.RuleOrigin
import skirout.editor.v1.type_catalog.TypeDefinitionId
import java.lang.reflect.InvocationTargetException
import java.net.URL
import java.net.URLClassLoader
import java.nio.file.Files
import java.nio.file.Path
import java.security.MessageDigest
import java.util.jar.JarFile

/**
 * One immutable artifact in a deployment. Keep its bytes fixed while in use and create a fresh
 * descriptor for a replacement, even when it occupies the same path.
 *
 * Without [ownEngineParts], the engine parts the artifact itself declares are left out and their classes never load,
 * while those of the capabilities and engine core it bundles stay. A host that only reads an engine's catalog asks for
 * that, since the engine's own parts need its platform.
 *
 * The deployment runs the accepted source parts in [runningSourceParts], or all of them when it is null. It only reads
 * the others: what they declare comes apart as [LoadedGeneratedProviders.described], and nothing they would run, such as
 * a registrar, is loaded.
 */
data class GeneratedProviderArtifact(
    val artifact: ArtifactId,
    val path: Path,
    val source: ContributionSourceId = ContributionSourceId(artifact.value),
    val acceptedSourceParts: Set<String>? = null,
    val ownEngineParts: Boolean = true,
    val runningSourceParts: Set<String>? = null,
) {
    internal fun runs(entry: GeneratedProviderIndexEntry): Boolean = runningSourceParts == null || entry.sourcePart in runningSourceParts

    internal fun accepts(entry: GeneratedProviderIndexEntry): Boolean =
        (acceptedSourceParts == null || entry.sourcePart in acceptedSourceParts) &&
            (runs(entry) || entry.kind !in RUN_ONLY_KINDS) &&
            (ownEngineParts || entry.kind != GeneratedProviderKind.EnginePart || entry.artifact != artifact.value)

    // A catalog can be activated many times from the same artifacts. Never cache by path.
    internal val fingerprint by lazy { ExecutionFingerprint().artifact(this) }
}

/** What serves only a host that runs the source part. */
private val RUN_ONLY_KINDS = setOf(GeneratedProviderKind.Registrar, GeneratedProviderKind.Capability)

private class ExecutionFingerprint {
    private val digest = MessageDigest.getInstance("SHA-256")

    fun frame(bytes: ByteArray) {
        digest.update(
            java.nio.ByteBuffer
                .allocate(Int.SIZE_BYTES)
                .putInt(bytes.size)
                .array(),
        )
        digest.update(bytes)
    }

    fun text(value: String) = frame(value.toByteArray(Charsets.UTF_8))

    fun finish(): ByteArray = digest.digest()

    fun artifact(artifact: GeneratedProviderArtifact): ByteArray {
        val buffer = ByteArray(8192)

        fun content(stream: java.io.InputStream) {
            val hash = MessageDigest.getInstance("SHA-256")
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                hash.update(buffer, 0, count)
            }
            frame(hash.digest())
        }
        text(artifact.artifact.value)
        text(artifact.source.value)
        text(artifact.acceptedSourceParts?.size?.toString() ?: "all")
        artifact.acceptedSourceParts?.sorted()?.forEach(::text)
        text(artifact.ownEngineParts.toString())
        text(artifact.runningSourceParts?.size?.toString() ?: "all")
        artifact.runningSourceParts?.sorted()?.forEach(::text)
        if (Files.isDirectory(artifact.path)) {
            Files.walk(artifact.path).use { paths ->
                val files = paths.filter { Files.isRegularFile(it) }.sorted().toList()
                text(files.size.toString())
                files.forEach { path ->
                    text(
                        artifact.path
                            .relativize(path)
                            .toString()
                            .replace('\\', '/'),
                    )
                    Files.newInputStream(path).use(::content)
                }
            }
        } else {
            JarFile(artifact.path.toFile()).use { jar ->
                val files =
                    jar
                        .entries()
                        .asSequence()
                        .filterNot { it.isDirectory }
                        .sortedBy { it.name }
                        .toList()
                text(files.size.toString())
                files.forEach { entry ->
                    text(entry.name)
                    jar.getInputStream(entry).use(::content)
                }
            }
        }
        return finish()
    }
}

fun interface GeneratedProviderInstantiator {
    fun instantiate(providerClass: Class<*>): Any
}

data class OwnedRealmCapability(
    val origin: ProviderOrigin,
    val provider: RealmCapabilityProvider,
)

data class OwnedRuntimeRegistrar(
    val origin: ProviderOrigin,
    val descriptor: RuntimeRegistrarDescriptor,
    val registrar: RuntimeRegistrar,
)

data class OwnedCollectionProjection(
    val origin: ProviderOrigin,
    val specification: com.typewritermc.presentation.CollectionProjectionSpec,
)

data class LoadedGeneratedProviders(
    val contributions: CatalogContributions,
    val capabilities: List<OwnedRealmCapability>,
    val registrars: List<OwnedRuntimeRegistrar>,
    val collectionProjections: List<OwnedCollectionProjection>,
    /** The engine parts an engine builds, from the source parts it accepted. */
    val engineParts: List<EnginePartProvider>,
    /** What the source parts this deployment only reads declare. None of it is in the lists above. */
    val described: DescribedProviders = DescribedProviders(),
)

/** What source parts another engine runs declare. A host builds only those [engineParts] that say what the others are. */
data class DescribedProviders(
    val contributions: CatalogContributions = CatalogContributions(emptyList()),
    val engineParts: List<EnginePartProvider> = emptyList(),
)

/**
 * Keeps one deployment's generated providers and their class loader alive while consumers retain leases.
 *
 * The deployment starts with an owner reference. [close] releases that reference once; existing leases keep the
 * loader open until their own closure. Retention remains possible after owner closure while a lease still exists.
 * This lifetime covers loading classes and resources, not shutdown of registrar jobs or other runtime resources.
 */
class GeneratedProviderDeployment internal constructor(
    val providers: LoadedGeneratedProviders,
    val facts: DeploymentFacts,
    val executionFingerprint: String,
    private val classLoader: URLClassLoader,
) : AutoCloseable {
    private val lock = Any()
    private var references = 1
    private var closeRequested = false

    fun retain(): ProviderLease =
        synchronized(lock) {
            check(references > 0) { "Generated provider deployment is closed." }
            references += 1
            DeploymentLease(this)
        }

    override fun close() {
        release(owner = true)
    }

    private fun release(owner: Boolean) {
        val closeClassLoader =
            synchronized(lock) {
                if (owner) {
                    if (closeRequested) return
                    closeRequested = true
                }
                check(references > 0) { "Generated provider deployment reference count is invalid." }
                references -= 1
                references == 0
            }
        if (closeClassLoader) classLoader.close()
    }

    private class DeploymentLease(
        private var deployment: GeneratedProviderDeployment?,
    ) : ProviderLease {
        override fun close() {
            val current = synchronized(this) { deployment.also { deployment = null } } ?: return
            current.release(owner = false)
        }
    }
}

/** Couples each retained provider to its deployment so catalog consumers also retain the provider's class loader. */
class RetainedOwnedProviderRegistry(
    private val delegate: OwnedProviderRegistry,
    private val deployment: GeneratedProviderDeployment,
) : OwnedProviderRegistry {
    override fun retain(origin: ProviderOrigin): ProviderLease {
        val provider = delegate.retain(origin)
        val incarnation =
            try {
                deployment.retain()
            } catch (failure: Throwable) {
                runCatching { provider.close() }.exceptionOrNull()?.let(failure::addSuppressed)
                throw failure
            }
        return CombinedProviderLease(provider, incarnation)
    }

    override fun configurations(): List<OwnedConfiguration> = delegate.configurations()

    override fun presentations(): List<OwnedPresentation> = delegate.presentations()

    override fun nativeBindings(): List<OwnedNativeBinding> = delegate.nativeBindings()

    override fun checks(): List<OwnedCheck> = delegate.checks()

    override fun dynamics(): List<OwnedDynamic> = delegate.dynamics()

    override fun formulas(): List<OwnedFormulaFunction> = delegate.formulas()
}

private class CombinedProviderLease(
    private var first: ProviderLease?,
    private var second: ProviderLease?,
) : ProviderLease {
    override fun close() {
        val leases =
            synchronized(this) {
                val current = listOfNotNull(first, second)
                first = null
                second = null
                current
            }
        val failures = leases.mapNotNull { runCatching { it.close() }.exceptionOrNull() }
        if (failures.isNotEmpty()) {
            val failure = failures.first()
            failures.drop(1).forEach(failure::addSuppressed)
            throw failure
        }
    }
}

/**
 * Turns artifact provider indexes into the contributions consumed by Realm or execution catalog assembly.
 *
 * Source part and provider kind filters apply before instantiation. Repeated provider classes must have matching
 * index metadata, class families, and shared artifact classes; the first matching artifact supplies their origin.
 * Indexed providers load from this deployment and must physically belong to the artifact claiming them.
 * Constructor dependencies share one [DeploymentRuntimeOwners] instance per load. Registrar domain selection
 * controls binding of registrar owners; loading itself does not call [RuntimeRegistrar.register].
 *
 * The caller owns the returned deployment and its leases. A failed load closes the newly created class loader.
 */
class GeneratedProviderLoader {
    fun load(
        artifacts: List<GeneratedProviderArtifact>,
        facts: DeploymentFacts,
        domain: DiscoveryDomainId,
        acceptedKinds: Set<GeneratedProviderKind> = GeneratedProviderKind.entries.toSet(),
        runtimeServices: Map<Class<*>, Any> = emptyMap(),
        parentClassLoader: ClassLoader = requireNotNull(javaClass.classLoader),
    ): GeneratedProviderDeployment {
        require(artifacts.map(GeneratedProviderArtifact::artifact).distinct().size == artifacts.size) {
            "Generated provider artifacts must have unique identities."
        }
        val indexed =
            artifacts
                .flatMap { artifact ->
                    readIndex(artifact)
                        .filter { entry -> entry.kind in acceptedKinds && artifact.accepts(entry) }
                        .map { entry -> IndexedProvider(artifact, entry) }
                }
        val canonical = canonicalProviders(indexed)
        val classLoader =
            GeneratedProviderClassLoader(
                artifacts.map { it.path.toUri().toURL() }.toTypedArray(),
                parentClassLoader,
                canonical.mapTo(linkedSetOf()) { it.entry.providerClass },
            )
        val owners = DeploymentRuntimeOwners(classLoader, runtimeServices)
        return try {
            val loaded =
                canonical
                    .map { indexedProvider ->
                        val artifact = indexedProvider.artifact
                        val entry = indexedProvider.entry
                        val providerClass = Class.forName(entry.providerClass, false, classLoader)
                        requirePhysicalOwner(providerClass, artifact)
                        requireProviderType(providerClass, entry.kind)
                        val instance =
                            try {
                                owners.resolve(providerClass)
                            } catch (failure: InvocationTargetException) {
                                throw IllegalStateException(
                                    "Cannot initialize ${entry.providerClass} from ${artifact.artifact.value}.",
                                    failure.cause ?: failure,
                                )
                            } catch (failure: ExceptionInInitializerError) {
                                throw IllegalStateException(
                                    "Cannot initialize ${entry.providerClass} from ${artifact.artifact.value}.",
                                    failure,
                                )
                            }
                        LoadedProvider(entry, origin(artifact, entry), instance, artifact.runs(entry))
                    }.sortedWith(compareBy({ it.origin.artifact.value }, { it.entry.sourcePart }, { it.entry.providerClass }))
            GeneratedProviderDeployment(
                with(owners) { assembleApart(loaded, domain) },
                facts,
                executionFingerprint(artifacts, facts, domain, acceptedKinds),
                classLoader,
            )
        } catch (failure: Throwable) {
            runCatching { classLoader.close() }.exceptionOrNull()?.let(failure::addSuppressed)
            throw failure
        }
    }

    /** Identifies executable content without depending on installation paths or archive timestamps. */
    private fun executionFingerprint(
        artifacts: List<GeneratedProviderArtifact>,
        facts: DeploymentFacts,
        domain: DiscoveryDomainId,
        kinds: Set<GeneratedProviderKind>,
    ): String =
        with(ExecutionFingerprint()) {
            text(domain.value)
            text(kinds.size.toString())
            kinds.sortedBy { it.key }.forEach { text(it.key) }
            text(facts.values.size.toString())
            facts.values.toSortedMap().forEach { (key, value) ->
                text(key)
                text(value)
            }
            text(artifacts.size.toString())
            artifacts.sortedBy { it.artifact.value }.forEach { frame(it.fingerprint) }
            finish().joinToString("") { "%02x".format(it) }
        }

    private fun requirePhysicalOwner(
        providerClass: Class<*>,
        artifact: GeneratedProviderArtifact,
    ) {
        val location =
            requireNotNull(providerClass.protectionDomain?.codeSource?.location) {
                "Generated provider ${providerClass.name} has no physical code source."
            }
        val actual = Path.of(location.toURI()).toRealPath()
        val expected = artifact.path.toRealPath()
        require(actual == expected) {
            "Generated provider ${providerClass.name} was indexed by ${artifact.artifact} at $expected but loaded from $actual."
        }
    }

    private fun requireProviderType(
        providerClass: Class<*>,
        kind: GeneratedProviderKind,
    ) {
        val expected =
            when (kind) {
                GeneratedProviderKind.Type -> GeneratedTypeProvider::class.java
                GeneratedProviderKind.NativeBinding -> NativeBindingFactory::class.java
                GeneratedProviderKind.Relation -> GeneratedRelationProvider::class.java
                GeneratedProviderKind.EndpointBindings -> GeneratedEndpointBindingsProvider::class.java
                GeneratedProviderKind.ConfigurationUse -> GeneratedConfigurationUseProvider::class.java
                GeneratedProviderKind.Rules -> GeneratedRulesProvider::class.java
                GeneratedProviderKind.Presentation -> GeneratedPresentationProvider::class.java
                GeneratedProviderKind.Check -> GeneratedCheckProvider::class.java
                GeneratedProviderKind.Capability -> GeneratedCapabilityProvider::class.java
                GeneratedProviderKind.Registrar -> GeneratedRuntimeRegistrarProvider::class.java
                GeneratedProviderKind.CollectionProjection -> GeneratedCollectionProjectionProvider::class.java
                GeneratedProviderKind.ResourceOperation -> GeneratedResourceOperationProvider::class.java
                GeneratedProviderKind.ResourceDisplay -> GeneratedResourceDisplayProvider::class.java
                GeneratedProviderKind.Formula -> GeneratedFormulaProvider::class.java
                GeneratedProviderKind.Dynamic -> GeneratedDynamicProvider::class.java
                GeneratedProviderKind.EnginePart -> EnginePartProvider::class.java
            }
        require(expected.isAssignableFrom(providerClass)) {
            "Generated ${kind.key} provider ${providerClass.name} must implement ${expected.name}."
        }
    }

    private fun readIndex(artifact: GeneratedProviderArtifact): List<GeneratedProviderIndexEntry> {
        val content =
            if (Files.isDirectory(artifact.path)) {
                val resource = artifact.path.resolve(GENERATED_PROVIDER_INDEX_PATH)
                if (Files.exists(resource)) Files.readString(resource) else ""
            } else {
                JarFile(artifact.path.toFile()).use { archive ->
                    val entry = archive.getJarEntry(GENERATED_PROVIDER_INDEX_PATH) ?: return emptyList()
                    archive.getInputStream(entry).bufferedReader().use { it.readText() }
                }
            }
        return GeneratedProviderIndex.parse(content)
    }

    private fun canonicalProviders(indexed: List<IndexedProvider>): List<IndexedProvider> {
        val classDigests = mutableMapOf<Path, Map<String, ByteArray>>()
        return indexed
            .groupBy { it.entry.providerClass }
            .values
            .map { copies ->
                val first = copies.first()
                if (copies.size == 1) return@map first
                val metadata = copies.map(IndexedProvider::entry).distinct()
                require(metadata.size == 1) {
                    "Generated provider class ${first.entry.providerClass} has conflicting index metadata in " +
                        copies.joinToString { it.artifact.artifact.value } + "."
                }
                val expected = readProviderClassFamily(first)
                val conflicting =
                    copies.drop(1).filter { copy ->
                        !sameClassFamily(expected, readProviderClassFamily(copy))
                    }
                require(conflicting.isEmpty()) {
                    "Generated provider class ${first.entry.providerClass} has conflicting physical definitions in " +
                        copies.joinToString { it.artifact.artifact.value } + "."
                }
                val artifactCopies = copies.map(IndexedProvider::artifact).distinctBy(GeneratedProviderArtifact::path)
                val sharedConflicts =
                    artifactCopies.indices
                        .flatMap { firstIndex ->
                            val firstArtifact = artifactCopies[firstIndex]
                            val firstDigests =
                                classDigests.getOrPut(firstArtifact.path) { readClassDigests(firstArtifact) }
                            (firstIndex + 1 until artifactCopies.size).flatMap { secondIndex ->
                                val secondArtifact = artifactCopies[secondIndex]
                                conflictingClasses(
                                    firstDigests,
                                    classDigests.getOrPut(secondArtifact.path) { readClassDigests(secondArtifact) },
                                )
                            }
                        }.distinct()
                        .sorted()
                require(sharedConflicts.isEmpty()) {
                    "Generated provider class ${first.entry.providerClass} has artifacts with conflicting shared classes: " +
                        sharedConflicts.take(20).joinToString() + "."
                }
                first
            }
    }

    private fun readProviderClassFamily(provider: IndexedProvider): Map<String, ByteArray> {
        val providerPath = provider.entry.providerClass.replace('.', '/')
        val classFile = "$providerPath.class"
        val nestedPrefix = "$providerPath\$"
        val family =
            if (Files.isDirectory(provider.artifact.path)) {
                val directory = provider.artifact.path.resolve(providerPath.substringBeforeLast('/'))
                if (!Files.isDirectory(directory)) {
                    emptyMap()
                } else {
                    Files.list(directory).use { entries ->
                        entries
                            .iterator()
                            .asSequence()
                            .filter { path ->
                                val relative =
                                    provider.artifact.path
                                        .relativize(path)
                                        .toString()
                                        .replace('\\', '/')
                                relative == classFile ||
                                    (relative.startsWith(nestedPrefix) && relative.endsWith(".class"))
                            }.associate { path ->
                                provider.artifact.path
                                    .relativize(path)
                                    .toString()
                                    .replace('\\', '/') to Files.readAllBytes(path)
                            }
                    }
                }
            } else {
                JarFile(provider.artifact.path.toFile()).use { archive ->
                    archive
                        .entries()
                        .asSequence()
                        .filter { entry ->
                            entry.name == classFile ||
                                (entry.name.startsWith(nestedPrefix) && entry.name.endsWith(".class"))
                        }.associate { entry -> entry.name to archive.getInputStream(entry).use { it.readBytes() } }
                }
            }
        require(classFile in family) {
            "Generated provider ${provider.entry.providerClass} is indexed by ${provider.artifact.artifact} but has no class file."
        }
        return family
    }

    private fun sameClassFamily(
        expected: Map<String, ByteArray>,
        actual: Map<String, ByteArray>,
    ): Boolean = expected.keys == actual.keys && expected.all { (name, bytes) -> bytes.contentEquals(actual.getValue(name)) }

    private fun readClassDigests(artifact: GeneratedProviderArtifact): Map<String, ByteArray> =
        if (Files.isDirectory(artifact.path)) {
            Files.walk(artifact.path).use { entries ->
                entries
                    .iterator()
                    .asSequence()
                    .filter { path -> Files.isRegularFile(path) && path.fileName.toString().endsWith(".class") }
                    .associate { path ->
                        artifact.path
                            .relativize(path)
                            .toString()
                            .replace('\\', '/') to sha256(Files.readAllBytes(path))
                    }
            }
        } else {
            JarFile(artifact.path.toFile()).use { archive ->
                archive
                    .entries()
                    .asSequence()
                    .filter { entry -> !entry.isDirectory && entry.name.endsWith(".class") }
                    .associate { entry -> entry.name to archive.getInputStream(entry).use { sha256(it.readBytes()) } }
            }
        }

    private fun conflictingClasses(
        expected: Map<String, ByteArray>,
        actual: Map<String, ByteArray>,
    ): List<String> =
        expected.keys
            .intersect(actual.keys)
            .filter { name -> !expected.getValue(name).contentEquals(actual.getValue(name)) }

    private fun sha256(bytes: ByteArray): ByteArray = MessageDigest.getInstance("SHA-256").digest(bytes)

    private fun origin(
        artifact: GeneratedProviderArtifact,
        entry: GeneratedProviderIndexEntry,
    ): ProviderOrigin {
        val key =
            contributionKey(
                source = artifact.source,
                sourcePart = entry.sourcePart,
                producer = GENERATED_PROVIDER_PRODUCER,
                name = ContributionName(entry.providerClass.replace('$', '_')),
            )
        return ProviderOrigin(
            owner = DeclarationOwner(source = key, localIdentity = entry.providerClass).requireValid(),
            artifact = artifact.artifact,
            sourcePart = entry.sourcePart,
        )
    }

    /** Keeps what the deployment only reads apart from what it runs. */
    context(owners: DeploymentRuntimeOwners)
    private fun assembleApart(
        loaded: List<LoadedProvider>,
        domain: DiscoveryDomainId,
    ): LoadedGeneratedProviders {
        val (running, read) = loaded.partition(LoadedProvider::runs)
        val described = assemble(read, domain)
        return assemble(running, domain).copy(described = DescribedProviders(described.contributions, described.engineParts))
    }

    context(owners: DeploymentRuntimeOwners)
    private fun assemble(
        loaded: List<LoadedProvider>,
        domain: DiscoveryDomainId,
    ): LoadedGeneratedProviders {
        val declarations = mutableListOf<OwnedTypeDeclaration>()
        val relations = mutableListOf<skirout.editor.v1.catalog.RelationContract>()
        val endpointBindings = mutableListOf<skirout.editor.v1.catalog.EndpointBindingTemplate>()
        val configurations = mutableListOf<OwnedConfiguration>()
        val configurationUses = mutableListOf<OwnedConfigurationUse>()
        val presentations = mutableListOf<OwnedPresentation>()
        val nativeBindings = mutableListOf<OwnedNativeBinding>()
        val checks = mutableListOf<Pair<LoadedProvider, GeneratedCheckProvider>>()
        val capabilities = mutableListOf<OwnedRealmCapability>()
        val registrars = mutableListOf<OwnedRuntimeRegistrar>()
        val engineParts = mutableListOf<EnginePartProvider>()
        val registrarIds = mutableSetOf<Pair<String, RuntimeRegistrarId>>()
        val collectionProjections = mutableListOf<OwnedCollectionProjection>()
        val operations = mutableListOf<com.typewritermc.operations.OperationDeclaration>()
        val displays = mutableListOf<OwnedResourceDisplay>()
        val formulas = mutableListOf<OwnedFormulaFunction>()
        val dynamics = mutableListOf<OwnedDynamic>()

        loaded.forEach { loadedProvider ->
            val origin = loadedProvider.origin
            when (loadedProvider.entry.kind) {
                GeneratedProviderKind.Type -> {
                    val provider = loadedProvider.require<GeneratedTypeProvider>()
                    declarations +=
                        OwnedTypeDeclaration(
                            origin,
                            provider.definition.requireValid(),
                            provider.display,
                            provider.nativeClass,
                            provider.searchKey,
                            provider.name,
                        )
                    provider.cases.forEach { case -> declarations += OwnedTypeDeclaration(origin, case.requireValid()) }
                }

                GeneratedProviderKind.NativeBinding -> {
                    nativeBindings += OwnedNativeBinding(origin, loadedProvider.require<NativeBindingFactory>())
                }

                GeneratedProviderKind.Relation -> {
                    relations += loadedProvider.require<GeneratedRelationProvider>().contract.requireValid()
                }

                GeneratedProviderKind.EndpointBindings -> {
                    endpointBindings +=
                        loadedProvider.require<GeneratedEndpointBindingsProvider>().bindings.onEach { it.requireValid() }
                }

                GeneratedProviderKind.ConfigurationUse -> {
                    val use = loadedProvider.require<GeneratedConfigurationUseProvider>().use
                    configurationUses += OwnedConfigurationUse(origin, use)
                }

                GeneratedProviderKind.Rules -> {
                    val provider = loadedProvider.require<GeneratedRulesProvider>()
                    configurations += OwnedConfiguration(origin, provider.target, provider)
                }

                GeneratedProviderKind.Presentation -> {
                    val provider = loadedProvider.require<GeneratedPresentationProvider>()
                    presentations += OwnedPresentation(origin, provider.descriptor(origin).requireValid(), provider, provider.references)
                }

                GeneratedProviderKind.Check -> {
                    checks += loadedProvider to loadedProvider.require<GeneratedCheckProvider>()
                }

                GeneratedProviderKind.Capability -> {
                    val factory = loadedProvider.require<GeneratedCapabilityProvider>()
                    capabilities +=
                        OwnedRealmCapability(
                            origin,
                            factory.bind(owners.capabilities),
                        )
                }

                GeneratedProviderKind.Registrar -> {
                    val provider = loadedProvider.require<GeneratedRuntimeRegistrarProvider>()
                    if (domain in provider.descriptor.domains) {
                        require(registrarIds.add(origin.owner.source.source.value to provider.descriptor.id)) {
                            "Duplicate runtime registrar ${provider.descriptor.id} in contribution source ${origin.owner.source.source.value}."
                        }
                        registrars += OwnedRuntimeRegistrar(origin, provider.descriptor, provider.bind(owners.instantiator))
                    }
                }

                GeneratedProviderKind.ResourceOperation -> {
                    operations += loadedProvider.require<GeneratedResourceOperationProvider>().contribute(origin)
                }

                GeneratedProviderKind.ResourceDisplay -> {
                    displays +=
                        OwnedResourceDisplay(
                            origin,
                            loadedProvider.require<GeneratedResourceDisplayProvider>().also { it.target.requireValid() },
                        )
                }

                GeneratedProviderKind.Formula -> {
                    formulas += loadedProvider.require<GeneratedFormulaProvider>().functions.map { OwnedFormulaFunction(origin, it) }
                }

                GeneratedProviderKind.Dynamic -> {
                    val ruleOrigin =
                        RuleOrigin(owner = TypeDefinitionId.qualified("dynamic", loadedProvider.entry.providerClass), ordinal = 0)
                    dynamics += OwnedDynamic(origin, ruleOrigin, loadedProvider.require<GeneratedDynamicProvider>())
                }

                GeneratedProviderKind.CollectionProjection -> {
                    collectionProjections +=
                        OwnedCollectionProjection(
                            origin,
                            loadedProvider.require<GeneratedCollectionProjectionProvider>().specification,
                        )
                }

                GeneratedProviderKind.EnginePart -> {
                    engineParts += loadedProvider.require<EnginePartProvider>()
                }
            }
        }
        val ownedChecks =
            checks.groupBy { it.second.target }.flatMap { (target, providers) ->
                providers.sortedBy { it.first.origin.owner.localIdentity }.mapIndexed { ordinal, (loadedProvider, provider) ->
                    OwnedCheck(loadedProvider.origin, RuleOrigin(owner = target, ordinal = ordinal), provider)
                }
            }
        return LoadedGeneratedProviders(
            contributions =
                CatalogContributions(
                    declarations = declarations,
                    relations = relations,
                    endpointBindings = endpointBindings,
                    configurations = configurations,
                    configurationUses = configurationUses,
                    presentations = presentations,
                    nativeBindings = nativeBindings,
                    checks = ownedChecks,
                    operations = operations,
                    displays = displays,
                    dynamics = dynamics,
                    formulas = formulas,
                ),
            capabilities = capabilities,
            registrars = registrars,
            collectionProjections = collectionProjections,
            engineParts = engineParts,
        )
    }
}

private class GeneratedProviderClassLoader(
    urls: Array<URL>,
    parent: ClassLoader,
    private val providerClasses: Set<String>,
) : URLClassLoader(urls, parent) {
    override fun loadClass(
        name: String,
        resolve: Boolean,
    ): Class<*> =
        synchronized(getClassLoadingLock(name)) {
            findLoadedClass(name)?.let { return@synchronized it }
            if (name in providerClasses || providerClasses.any { provider -> name.startsWith("$provider\$") }) {
                runCatching { findClass(name) }.getOrNull()?.let { providerClass ->
                    if (resolve) resolveClass(providerClass)
                    return@synchronized providerClass
                }
            }
            super.loadClass(name, resolve)
        }
}

private data class LoadedProvider(
    val entry: GeneratedProviderIndexEntry,
    val origin: ProviderOrigin,
    val instance: Any,
    val runs: Boolean,
) {
    inline fun <reified T : Any> require(): T =
        requireNotNull(instance as? T) {
            "Generated ${entry.kind.key} provider ${entry.providerClass} must implement ${T::class.qualifiedName}."
        }
}

private data class IndexedProvider(
    val artifact: GeneratedProviderArtifact,
    val entry: GeneratedProviderIndexEntry,
)

private val GENERATED_PROVIDER_PRODUCER = ProducerId("sdk")
