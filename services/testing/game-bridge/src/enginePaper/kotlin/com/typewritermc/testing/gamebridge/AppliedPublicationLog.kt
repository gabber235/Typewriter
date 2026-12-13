package com.typewritermc.testing.gamebridge

import com.typewritermc.engine.runtime.EngineContentDeliveryHealth
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filterIsInstance
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import java.nio.file.Files
import java.nio.file.Path
import java.nio.file.StandardOpenOption

/**
 * Appends each publication an engine applied to [file], one id per line, in the order it applied them: a reader waits
 * for the line of the publication it expects, so a later publication applied first never hides it.
 */
class AppliedPublicationLog(
    private val file: Path,
) {
    /** Follows [health] on [scope] until it ends: each new applied publication is appended once. */
    fun follow(
        health: Flow<EngineContentDeliveryHealth>,
        scope: CoroutineScope,
    ): Job =
        scope.launch {
            health
                .filterIsInstance<EngineContentDeliveryHealth.Active>()
                .map { it.publication.value }
                .distinctUntilChanged()
                .collect(::append)
        }

    private fun append(publication: String) {
        Files.createDirectories(file.parent)
        Files.writeString(file, "$publication\n", StandardOpenOption.CREATE, StandardOpenOption.APPEND)
    }
}
