package com.typewritermc.testing.gamebridge

import com.typewritermc.engine.runtime.EngineContentDelivery
import com.typewritermc.events.EnginePart
import kotlinx.coroutines.CoroutineScope
import java.nio.file.Path

/**
 * Appends each publication this engine applied to the file [APPLIED_PUBLICATIONS_FILE] names, for the game
 * requirements, on the deployment's [scope] until it ends. The game Paper's environment names the file; without it the
 * part reports nothing.
 */
class ReportsAppliedPublications(
    delivery: EngineContentDelivery,
    scope: CoroutineScope,
) : EnginePart {
    init {
        System.getenv(APPLIED_PUBLICATIONS_FILE)?.let { AppliedPublicationLog(Path.of(it)).follow(delivery.health, scope) }
    }
}

/** The environment variable that names the file [ReportsAppliedPublications] appends to. */
const val APPLIED_PUBLICATIONS_FILE = "TYPEWRITER_APPLIED_PUBLICATIONS_FILE"
