package com.typewritermc.loader.api

import com.typewritermc.imprint.CapabilityExtensionSourcePart
import com.typewritermc.imprint.CommonExtensionSourcePart
import com.typewritermc.imprint.EngineExtensionSourcePart
import com.typewritermc.imprint.EngineManifest
import com.typewritermc.imprint.ExtensionManifest
import com.typewritermc.imprint.ExtensionSourcePart

/**
 * The parts of this extension whose classes a host without a game platform can load: the common part, and each capability
 * part one of [engines] bundles every capability of. An engine part needs that engine's platform, and a part that needs a
 * plugin may use the plugin's classes, which only a game server has.
 */
fun ExtensionManifest.platformFreeSourceParts(engines: List<EngineManifest>): Set<String> {
    val bundled = engines.map { engine -> engine.resolvedCapabilities.mapTo(hashSetOf()) { it.id } }
    val parts = sourceParts.associateBy(ExtensionSourcePart::name)

    fun loads(part: ExtensionSourcePart): Boolean =
        when (part) {
            is CommonExtensionSourcePart -> {
                true
            }

            is EngineExtensionSourcePart -> {
                false
            }

            is CapabilityExtensionSourcePart -> {
                part.plugins.isEmpty() &&
                    bundled.any { capabilities -> part.resolved.all { it.id in capabilities } } &&
                    part.includes.all { loads(parts.getValue(it)) }
            }
        }
    return sourceParts.filter(::loads).mapTo(linkedSetOf()) { it.name }
}
