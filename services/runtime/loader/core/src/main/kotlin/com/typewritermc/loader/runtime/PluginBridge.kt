package com.typewritermc.loader.runtime

import com.typewritermc.loader.HostPlugins
import com.typewritermc.loader.api.HostedExtensionArtifact
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.SourcePartDisposition
import java.net.URL
import java.net.URLClassLoader
import java.util.Collections
import java.util.Enumeration

/**
 * The class loader of a runtime at [placement] whose artifact is [runtime]: [parent] first, then the runtime artifact,
 * then, for a class or resource the artifact lacks, the class loader of each Paper plugin a source part of [extensions]
 * eligible at [placement] uses. The artifact comes before every plugin, so a library a plugin bundles never replaces
 * the engine's own copy.
 *
 * A loaded part whose plugin the host no longer enables refuses staging: the Realm projected it while the plugin was
 * enabled, and the host's next presence answer, which no longer reports it, projects the host again without the part.
 */
internal fun HostPlugins.runtimeClassLoader(
    runtime: URL,
    parent: ClassLoader,
    placement: RuntimePlacement,
    extensions: List<HostedExtensionArtifact>,
): URLClassLoader {
    val loaders = linkedMapOf<String, ClassLoader>()
    extensions.forEach { extension ->
        val loaded = extension.eligibleParts(placement)
        extension.manifest.sourceParts
            .filter { it.name in loaded }
            .forEach { part ->
                part.plugins.forEach { plugin ->
                    loaders.getOrPut(plugin.name) {
                        classLoader(plugin.name)
                            ?: error(
                                "Source part ${part.name} of ${extension.id} needs the ${plugin.name} plugin, which this host has not enabled.",
                            )
                    }
                }
            }
    }
    return PluginBridgeClassLoader(runtime, parent, loaders.values.toList())
}

/** The names of this extension's source parts the Realm made eligible at [placement]. */
private fun HostedExtensionArtifact.eligibleParts(placement: RuntimePlacement): Set<String> =
    sourceParts.mapNotNullTo(linkedSetOf()) { part ->
        val eligible = part.disposition as? SourcePartDisposition.Eligible
        part.name.takeIf { eligible != null && placement in eligible.placements }
    }

/** Resolves classes and resources from its parent first, then from [runtime], then from each of [plugins] in order. */
private class PluginBridgeClassLoader(
    runtime: URL,
    parent: ClassLoader,
    private val plugins: List<ClassLoader>,
) : URLClassLoader(arrayOf(runtime), parent) {
    override fun findClass(name: String): Class<*> {
        val missing =
            try {
                return super.findClass(name)
            } catch (miss: ClassNotFoundException) {
                miss
            }
        plugins.forEach { plugin ->
            try {
                return plugin.loadClass(name)
            } catch (miss: ClassNotFoundException) {
                missing.addSuppressed(miss)
            }
        }
        throw missing
    }

    override fun findResource(name: String): URL? = super.findResource(name) ?: plugins.firstNotNullOfOrNull { it.getResource(name) }

    override fun findResources(name: String): Enumeration<URL> =
        Collections.enumeration(
            Collections.list(super.findResources(name)) +
                plugins.flatMap {
                    Collections.list(it.getResources(name))
                },
        )
}
