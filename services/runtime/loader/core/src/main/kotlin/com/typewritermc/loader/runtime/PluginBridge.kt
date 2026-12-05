package com.typewritermc.loader.runtime

import com.typewritermc.loader.HostPlugins
import com.typewritermc.loader.api.HostedExtensionArtifact
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.SourcePartDisposition
import java.net.URL
import java.util.Collections
import java.util.Enumeration

/**
 * The class loader a runtime at [placement] loads under: [parent] first, then the class loader of each Paper plugin a
 * source part of [extensions] eligible at [placement] uses. Without such parts it is [parent] itself.
 *
 * A loaded part whose plugin the host no longer enables refuses staging: the Realm projected it while the plugin was
 * enabled, and the host's next presence answer, which no longer reports it, projects the host again without the part.
 */
internal fun HostPlugins.bridge(
    parent: ClassLoader,
    placement: RuntimePlacement,
    extensions: List<HostedExtensionArtifact>,
): ClassLoader {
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
    return if (loaders.isEmpty()) parent else PluginBridgeClassLoader(parent, loaders.values.toList())
}

/** The names of this extension's source parts the Realm made eligible at [placement]. */
private fun HostedExtensionArtifact.eligibleParts(placement: RuntimePlacement): Set<String> =
    sourceParts.mapNotNullTo(linkedSetOf()) { part ->
        val eligible = part.disposition as? SourcePartDisposition.Eligible
        part.name.takeIf { eligible != null && placement in eligible.placements }
    }

/** Resolves classes and resources from its parent first, then from each of [plugins] in order. */
private class PluginBridgeClassLoader(
    parent: ClassLoader,
    private val plugins: List<ClassLoader>,
) : ClassLoader(parent) {
    override fun findClass(name: String): Class<*> {
        val missing = ClassNotFoundException(name)
        plugins.forEach { plugin ->
            try {
                return plugin.loadClass(name)
            } catch (miss: ClassNotFoundException) {
                missing.addSuppressed(miss)
            }
        }
        throw missing
    }

    override fun findResource(name: String): URL? = plugins.firstNotNullOfOrNull { it.getResource(name) }

    override fun findResources(name: String): Enumeration<URL> =
        Collections.enumeration(
            plugins.flatMap {
                Collections.list(it.getResources(name))
            },
        )
}
