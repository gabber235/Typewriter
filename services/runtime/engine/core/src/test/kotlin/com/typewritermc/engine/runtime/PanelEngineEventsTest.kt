@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.engine.runtime

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.boundPath
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GENERATED_PROVIDER_INDEX_PATH
import com.typewritermc.discovery.GeneratedProviderInstantiator
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.GeneratedRuntimeRegistrarProvider
import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeRegistrarDescriptor
import com.typewritermc.discovery.RuntimeRegistrarId
import com.typewritermc.engine.delivery.EngineDelivery
import com.typewritermc.engine.delivery.testing.NameAsked
import com.typewritermc.engine.delivery.testing.NameAskedBindingFactory
import com.typewritermc.engine.delivery.testing.NameAskedDefinition
import com.typewritermc.engine.delivery.testing.NameAskedShape
import com.typewritermc.engine.pages.Definition
import com.typewritermc.engine.runtime.testing.wiredDeploymentContext
import com.typewritermc.engine.session.SessionTimings
import com.typewritermc.engine.session.testing.OnlineSet
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.ActionRequest
import com.typewritermc.events.EnginePart
import com.typewritermc.events.EnginePartDependencies
import com.typewritermc.events.EnginePartProvider
import com.typewritermc.events.EventShape
import com.typewritermc.events.ExposedEvent
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.Origin
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ArtifactKind
import com.typewritermc.imprint.ArtifactRequirement
import com.typewritermc.imprint.ArtifactVersion
import com.typewritermc.imprint.CapabilityExtensionSourcePart
import com.typewritermc.imprint.CommonExtensionSourcePart
import com.typewritermc.imprint.EngineExtensionSourcePart
import com.typewritermc.imprint.EngineManifest
import com.typewritermc.imprint.ExtensionManifest
import com.typewritermc.imprint.ExtensionSourcePart
import com.typewritermc.imprint.PluginRequirement
import com.typewritermc.imprint.ResolvedArtifact
import com.typewritermc.imprint.VersionConstraint
import com.typewritermc.library.Book
import com.typewritermc.loader.api.EngineImplementationArtifact
import com.typewritermc.loader.api.EngineImplementationTarget
import com.typewritermc.loader.api.HostedArtifact
import com.typewritermc.loader.api.HostedArtifactPackage
import com.typewritermc.loader.api.HostedDeploymentContext
import com.typewritermc.loader.api.HostedExtensionArtifact
import com.typewritermc.loader.api.HostedSourcePart
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.SourcePartDisposition
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.stored.StoredCodec
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldStartWith
import io.kotest.matchers.types.shouldBeInstanceOf
import org.koin.dsl.module
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.nio.file.Files
import java.nio.file.Path
import java.util.jar.JarEntry
import java.util.jar.JarFile
import java.util.jar.JarOutputStream
import kotlin.io.path.isDirectory
import kotlin.io.path.name
import kotlin.reflect.KClass

/** What the panel engine learns of the events only the deployment's game engine runs, from the artifacts a host stages. */
val PanelEngineEventsTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("a panel engine knows an event of a capability part and who may ask for it, and runs nothing of that part") {
        staged(panelContext()) { delivery, own ->
            val read = delivery.read(EVENT).shouldBeInstanceOf<NameAsked>()

            read.protagonist shouldBe PLAYER
            read.into.location shouldBe NAME
            delivery.exposes(read) shouldBe true
            delivery.subjectOf(read) shouldBe PLAYER
            delivery.permits(read, ActionRequest(originOf("author"), PLAYER)) shouldBe true
            delivery.permits(read, ActionRequest(originOf("stranger"), PLAYER)) shouldBe false
            // The panel engine's own content and stored values stay without the game's types.
            unreadable { own.event(EVENT) }
        }
    }

    for ((why, part) in listOf<Pair<String, () -> ExtensionSourcePart>>(
        "needs a plugin" to { capabilityPart(plugins = listOf(PluginRequirement("Vault"))) },
        "needs a capability the game engine lacks" to { capabilityPart(needs = ArtifactId("fixture:absent")) },
        "is written for the game engine itself" to
            {
                EngineExtensionSourcePart(
                    PART,
                    ArtifactRequirement(GAME, VersionConstraint("^1")),
                    ResolvedArtifact(GAME, VERSION, ArtifactKind.ENGINE),
                )
            },
    )) {
        test("a panel engine does not know the events of a part that $why") {
            staged(panelContext(part())) { delivery, _ ->
                unreadable { delivery.read(EVENT) }
            }
        }
    }

    test("a panel engine does not know the events of a part the deployment did not select for its game engine") {
        staged(panelContext(selected = listOf("common"))) { delivery, _ ->
            unreadable { delivery.read(EVENT) }
        }
    }
}

private fun unreadable(read: () -> Unit) {
    shouldThrow<IllegalArgumentException> { read() }.message.orEmpty() shouldStartWith "Invalid stored payload"
}

/** Stages a panel engine for [context] and gives [body] its delivery and the codec of what it runs itself. */
private suspend fun staged(
    context: HostedDeploymentContext,
    body: suspend (EngineDelivery, StoredCodec) -> Unit,
) {
    lateinit var delivery: EngineDelivery
    lateinit var own: StoredCodec
    val kind =
        module {
            single<SessionTimings> { SessionHarness.SHORT }
            single<OnlineSessions> { OnlineSet() }
            single(createdAtStart = true) {
                own = get()
                delivery = get()
                StagedParts
            }
        }
    val runtime = EngineDeployment(kind).stage(context)
    try {
        body(delivery, own)
    } finally {
        runtime.close()
    }
}

/** Marks that the parts a test reads were taken from the deployment's Koin. */
private object StagedParts

private val VERSION = ArtifactVersion("1.0.0")
private val PANEL = ArtifactId("fixture:panel")
private val GAME = ArtifactId("fixture:game")
private val EXTENSION = ArtifactId("fixture:extension")
private val CAPABILITY = ArtifactId("fixture:capability")
private const val PART = "capabilityGame"
private val ON_PANEL = SourcePartDisposition.Eligible(setOf(RuntimePlacement.PANEL_ENGINE))

private val PLAYER = Protagonist(PrincipalId("minecraft", "6f1f5bc4-3b1c-4c3f-9d3e-0c3b7f0a1d11"))
private val NAME = ValueLocation.of(ResourceId(value = "quest"), ValuePath.root.field("name"))

/** The event as a panel sends it: encoded by a deployment that has its type. */
private val EVENT by lazy {
    val catalog = FixtureCatalog(listOf(NameAskedDefinition), listOf(NameAskedBindingFactory))
    val values = FormulaPublication(saidEntry("start"), catalog = catalog).content().values
    StoredCodec(values.catalog, values.bindings).encode(NameAsked(PLAYER, boundPath(NAME, ScalarKind.TEXT.use)))
}

private fun originOf(user: String): Origin {
    val principal = PrincipalId(PrincipalId.USER, user)
    return Origin(Session(Protagonist(principal), SessionId("tab")), principal)
}

private fun capabilityPart(
    needs: ArtifactId = CAPABILITY,
    plugins: List<PluginRequirement> = emptyList(),
) = CapabilityExtensionSourcePart(
    name = PART,
    requirements = listOf(ArtifactRequirement(needs, VersionConstraint("^1"))),
    resolved = listOf(ResolvedArtifact(needs, VERSION, ArtifactKind.CAPABILITY)),
    plugins = plugins,
)

/**
 * A panel engine beside a game engine it does not run, in a deployment with one extension whose [part] only the game
 * engine runs. The game engine runs the [selected] parts of it.
 */
private fun panelContext(
    part: ExtensionSourcePart = capabilityPart(),
    selected: List<String> = listOf(PART, "common"),
): HostedDeploymentContext {
    val directory = Files.createTempDirectory("panel-engine-events")
    val extension =
        providerJar(
            directory.resolve("extension.jar"),
            EXTENSION,
            GeneratedProviderKind.Type to NameAskedDefinition::class,
            GeneratedProviderKind.NativeBinding to NameAskedBindingFactory::class,
            GeneratedProviderKind.EnginePart to NameAskedShapeProvider::class,
            GeneratedProviderKind.EnginePart to NameAskedInPanelProvider::class,
            GeneratedProviderKind.EnginePart to GameplayProvider::class,
            GeneratedProviderKind.Registrar to GameplayRegistrarProvider::class,
        )
    val game = providerJar(directory.resolve("game.jar"), GAME, GeneratedProviderKind.EnginePart to PlatformPartProvider::class)
    val base = wiredDeploymentContext()
    return base.copy(
        identity = base.identity.copy(placement = RuntimePlacement.PANEL_ENGINE),
        artifacts =
            HostedArtifactPackage(
                // Engine core and the core artifact are bundled in a panel engine, and are two artifacts on a test's class path.
                runtimeArtifact = HostedArtifact(Definition::class.codeSource(), engineManifest(PANEL)),
                extensions =
                    listOf(
                        HostedExtensionArtifact(
                            id = ArtifactId("typewritermc:core"),
                            path = Book::class.codeSource(),
                            manifest = extensionManifest(ArtifactId("typewritermc:core")),
                            sourceParts = listOf(HostedSourcePart("main", ON_PANEL)),
                        ),
                        HostedExtensionArtifact(
                            id = EXTENSION,
                            path = extension,
                            manifest = extensionManifest(EXTENSION, part),
                            sourceParts =
                                listOf(
                                    HostedSourcePart("common", ON_PANEL),
                                    HostedSourcePart(PART, SourcePartDisposition.Ineligible(listOf("The panel engine is no game."))),
                                ),
                        ),
                    ),
                catalogArtifacts = listOf(HostedArtifact(game, engineManifest(GAME, listOf(CAPABILITY)))),
            ),
        publicationTarget = target(RuntimePlacement.PRIMARY_ENGINE, GAME, listOf(implementation(EXTENSION, selected.sorted()))),
        engineImplementation = target(RuntimePlacement.PANEL_ENGINE, PANEL),
    )
}

private fun target(
    placement: RuntimePlacement,
    engine: ArtifactId,
    extensions: List<EngineImplementationArtifact> = emptyList(),
) = EngineImplementationTarget(placement, implementation(engine, emptyList()), extensions)

private fun implementation(
    id: ArtifactId,
    sourceParts: List<String>,
) = EngineImplementationArtifact(id, VERSION, ArtifactDigest.sha256(id.value.encodeToByteArray()), sourceParts)

private fun engineManifest(
    id: ArtifactId,
    capabilities: List<ArtifactId> = emptyList(),
) = EngineManifest(
    id = id,
    version = VERSION,
    hostApi = VersionConstraint("^1"),
    runtimeEntrypointClass = "fixture.Engine",
    directCapabilities = emptyList(),
    resolvedCapabilities = capabilities.map { ResolvedArtifact(it, VERSION, ArtifactKind.CAPABILITY) },
    bundledComponents = emptyList(),
    contributions = emptyList(),
)

private fun extensionManifest(
    id: ArtifactId,
    vararg parts: ExtensionSourcePart,
) = ExtensionManifest(
    id = id,
    version = VERSION,
    sourceParts = listOf(CommonExtensionSourcePart()) + parts,
    buildProvenance = emptyList(),
    contributions = emptyList(),
)

/** A JAR of [owner] at [path] whose [PART] declares [providers], with the classes each provider is compiled to. */
private fun providerJar(
    path: Path,
    owner: ArtifactId,
    vararg providers: Pair<GeneratedProviderKind, KClass<*>>,
): Path {
    JarOutputStream(Files.newOutputStream(path)).use { archive ->
        fun entry(
            name: String,
            bytes: ByteArray,
        ) {
            archive.putNextEntry(JarEntry(name))
            archive.write(bytes)
            archive.closeEntry()
        }
        val index = providers.joinToString("") { (kind, type) -> "${kind.key}\t${type.java.name}\t$PART\t${owner.value}\n" }
        entry(GENERATED_PROVIDER_INDEX_PATH, index.encodeToByteArray())
        providers.forEach { (_, type) -> type.compiledClasses().forEach { (name, bytes) -> entry(name, bytes) } }
    }
    return path
}

/** The class files of this class and of those nested in it, by their path. */
private fun KClass<*>.compiledClasses(): Map<String, ByteArray> {
    val own = java.name.replace('.', '/')

    fun belongs(file: String) = file == "$own.class" || (file.startsWith("$own$") && file.endsWith(".class"))
    val source = codeSource()
    if (source.isDirectory()) {
        val directory = own.substringBeforeLast('/')
        return Files.list(source.resolve(directory)).use { files ->
            files.toList().filter { belongs("$directory/${it.name}") }.associate { "$directory/${it.name}" to Files.readAllBytes(it) }
        }
    }
    return JarFile(source.toFile()).use { jar ->
        jar
            .entries()
            .toList()
            .filter { belongs(it.name) }
            .associate { it.name to jar.getInputStream(it).readBytes() }
    }
}

private fun KClass<*>.codeSource(): Path =
    Path.of(
        java.protectionDomain.codeSource.location
            .toURI(),
    )

/** Lets only the author ask for a name. */
internal class NameAskedInPanel : ExposedEvent<NameAsked> {
    override val event = NameAsked::class

    override suspend fun permits(
        event: NameAsked,
        request: ActionRequest,
    ): Boolean = request.origin.principal == PrincipalId(PrincipalId.USER, "author")
}

internal class NameAskedInPanelProvider : EnginePartProvider {
    override val type = NameAskedInPanel::class
    override val binds = listOf(NameAskedInPanel::class, ExposedEvent::class, EnginePart::class)

    override fun create(dependencies: EnginePartDependencies) = NameAskedInPanel()
}

internal class NameAskedShapeProvider : EnginePartProvider {
    override val type = NameAskedShape::class
    override val binds = listOf(NameAskedShape::class, EventShape::class, EnginePart::class)

    override fun create(dependencies: EnginePartDependencies) = NameAskedShape()
}

/** A rule of the game: whoever builds it runs the game. */
internal class GameplayProvider : EnginePartProvider {
    override val type = EnginePart::class
    override val binds = listOf(HandlerPlan::class, EnginePart::class)

    override fun create(dependencies: EnginePartDependencies): EnginePart = error("Only the game engine runs this rule.")
}

internal class GameplayRegistrarProvider : GeneratedRuntimeRegistrarProvider {
    override val descriptor = RuntimeRegistrarDescriptor(RuntimeRegistrarId("fixture.gameplay"), setOf(DiscoveryDomains.Execution))

    override fun bind(instantiator: GeneratedProviderInstantiator): RuntimeRegistrar = error("Only the game engine runs this registrar.")
}

/** A part of the game engine itself, whose platform is missing everywhere else, so even loading it there fails. */
internal class PlatformPartProvider : EnginePartProvider {
    override val type = EnginePart::class
    override val binds = listOf(ExposedEvent::class, EnginePart::class)

    init {
        error("The game's platform is not here.")
    }

    override fun create(dependencies: EnginePartDependencies): EnginePart = error("The game's platform is not here.")
}
