package com.typewritermc.loader.runtime.testing

import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.ArtifactKind
import com.typewritermc.imprint.ArtifactRequirement
import com.typewritermc.imprint.ArtifactVersion
import com.typewritermc.imprint.CommonExtensionSourcePart
import com.typewritermc.imprint.EngineExtensionSourcePart
import com.typewritermc.imprint.ExtensionManifest
import com.typewritermc.imprint.PluginRequirement
import com.typewritermc.imprint.ResolvedArtifact
import com.typewritermc.imprint.VersionConstraint
import com.typewritermc.loader.EnabledPlugin
import com.typewritermc.loader.HostPlugins
import com.typewritermc.loader.api.HostedExtensionArtifact
import com.typewritermc.loader.api.HostedSourcePart
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.SourcePartDisposition
import java.net.URL
import java.net.URLClassLoader
import java.nio.file.Files
import java.nio.file.Path

/** Stands in for a class of a plugin's API: [pluginClassLoader] holds it apart from the test class path. */
class PluginApiStandIn

/** The resource path of [PluginApiStandIn]'s class file. */
val PLUGIN_API_STAND_IN_PATH = PluginApiStandIn::class.java.name.replace('.', '/') + ".class"

/** A new class directory, as a runtime artifact or a plugin JAR, holding [PluginApiStandIn] when [withStandIn]. */
fun classDirectory(withStandIn: Boolean): URL {
    val root = Files.createTempDirectory("classes")
    if (withStandIn) {
        val target = root.resolve(PLUGIN_API_STAND_IN_PATH)
        Files.createDirectories(target.parent)
        requireNotNull(PluginApiStandIn::class.java.getResourceAsStream("/$PLUGIN_API_STAND_IN_PATH")).use { Files.copy(it, target) }
    }
    return root.toUri().toURL()
}

/** A class loader of a plugin whose only class is [PluginApiStandIn], seen by no other class loader of the test. */
fun pluginClassLoader(): ClassLoader = URLClassLoader(arrayOf(classDirectory(withStandIn = true)), ClassLoader.getPlatformClassLoader())

/**
 * Extension `fixture:integrations` as a primary engine host stages it: its part `vault` uses the `Vault` plugin and
 * part `paper` uses none, and only the parts in [loadedParts] are eligible on the primary engine.
 */
fun integrationsExtension(loadedParts: Set<String>): HostedExtensionArtifact {
    val paper = ResolvedArtifact(ArtifactId("typewritermc:paper"), ArtifactVersion("1.0.0"), ArtifactKind.ENGINE)
    val requirement = ArtifactRequirement(paper.id, VersionConstraint("^1"))
    val manifest =
        ExtensionManifest(
            id = ArtifactId("fixture:integrations"),
            version = ArtifactVersion("1.0.0"),
            sourceParts =
                listOf(
                    CommonExtensionSourcePart(),
                    EngineExtensionSourcePart("paper", requirement, paper),
                    EngineExtensionSourcePart("vault", requirement, paper, plugins = listOf(PluginRequirement("Vault"))),
                ),
            buildProvenance = emptyList(),
            contributions = emptyList(),
        )
    return HostedExtensionArtifact(
        id = manifest.id,
        path = Path.of("integrations.jar"),
        manifest = manifest,
        sourceParts =
            listOf("paper", "vault").map { part ->
                HostedSourcePart(
                    part,
                    if (part in loadedParts) {
                        SourcePartDisposition.Eligible(setOf(RuntimePlacement.PRIMARY_ENGINE))
                    } else {
                        SourcePartDisposition.Ineligible(listOf("not loaded"))
                    },
                )
            },
    )
}

/** The plugins of a host that enabled each plugin of [loaders], by name, with that class loader. */
class EnabledHostPlugins(
    private val loaders: Map<String, ClassLoader>,
) : HostPlugins {
    override fun enabled() = loaders.keys.map { EnabledPlugin(it, "1.0.0") }

    override fun classLoader(name: String) = loaders[name]
}
