package com.typewritermc.engine.runtime

import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.events.EnginePartProvider
import com.typewritermc.events.EventShape
import com.typewritermc.events.ExposedEvent
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.COMMON_SOURCE_PART
import com.typewritermc.imprint.EngineManifest
import com.typewritermc.loader.api.HostedArtifact
import com.typewritermc.loader.api.HostedDeploymentContext
import com.typewritermc.loader.api.HostedExtensionArtifact
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.SourcePartDisposition
import com.typewritermc.loader.api.platformFreeSourceParts

/**
 * What this engine loads: itself and the source parts it runs. The panel engine also reads what the deployment's game
 * engine runs, so it knows the events a user may ask that engine for. The runtime comes first, as the first artifact that
 * holds a shared provider owns it.
 */
internal fun HostedDeploymentContext.providerArtifacts(): List<GeneratedProviderArtifact> {
    val game = gameEngine()
    return buildList {
        add(GeneratedProviderArtifact(artifact = artifacts.runtimeArtifact.manifest.id, path = artifacts.runtimeArtifact.path))
        artifacts.extensions.forEach { extension ->
            val running = extension.partsRunningOn(identity.placement)
            val accepted = running + game?.readableParts?.get(extension.id).orEmpty()
            if (accepted.isNotEmpty()) {
                add(
                    GeneratedProviderArtifact(
                        artifact = extension.id,
                        path = extension.path,
                        acceptedSourceParts = accepted,
                        runningSourceParts = running,
                    ),
                )
            }
        }
        game?.let {
            add(
                GeneratedProviderArtifact(
                    artifact = it.artifact.manifest.id,
                    path = it.artifact.path,
                    // They need the game's platform.
                    ownEngineParts = false,
                    runningSourceParts = emptySet(),
                ),
            )
        }
    }
}

private fun HostedExtensionArtifact.partsRunningOn(placement: RuntimePlacement): Set<String> {
    val eligible =
        sourceParts.mapNotNullTo(linkedSetOf()) { part ->
            part.name.takeIf { (part.disposition as? SourcePartDisposition.Eligible)?.placements?.contains(placement) == true }
        }
    return if (eligible.isEmpty()) eligible else eligible + COMMON_SOURCE_PART
}

/** The game engine of a deployment as the panel engine reads it, with the parts it selected of each extension. */
private class GameEngine(
    val artifact: HostedArtifact<*>,
    val readableParts: Map<ArtifactId, Set<String>>,
)

/** Null for an engine that answers no panel users, and when the panel engine is the deployment's only engine. */
private fun HostedDeploymentContext.gameEngine(): GameEngine? {
    val target = publicationTarget.engine.id
    if (identity.placement != RuntimePlacement.PANEL_ENGINE || target == artifacts.runtimeArtifact.manifest.id) return null
    val artifact =
        requireNotNull(artifacts.catalogArtifacts.firstOrNull { it.manifest.id == target }) {
            "The panel engine needs the artifact of the deployment's engine $target."
        }
    val manifest = requireNotNull(artifact.manifest as? EngineManifest) { "The deployment's engine $target has no engine manifest." }
    val selected = publicationTarget.extensions.associate { it.id to it.sourceParts.toSet() }
    val readable =
        artifacts.extensions.associate { extension ->
            extension.id to extension.manifest.platformFreeSourceParts(listOf(manifest)).intersect(selected[extension.id].orEmpty())
        }
    return GameEngine(artifact, readable)
}

/**
 * This part as an engine that never runs its events holds it: what the event is and who may ask for it, and no other role
 * the part has. Null for a part that says neither.
 */
internal fun EnginePartProvider.asEventDescription(): EnginePartProvider? {
    val roles = binds.filter { it == ExposedEvent::class || it == EventShape::class }
    if (roles.isEmpty()) return null
    return object : EnginePartProvider by this {
        override val binds = roles
    }
}
