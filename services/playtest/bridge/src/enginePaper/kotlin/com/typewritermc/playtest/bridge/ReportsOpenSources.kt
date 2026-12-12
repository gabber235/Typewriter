package com.typewritermc.playtest.bridge

import com.typewritermc.engine.events.OpenSources
import com.typewritermc.events.EnginePart
import com.typewritermc.playtest.plugin.SourceWaits
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/**
 * Reports each change of the sources this engine deployment has open to the Playtest plugin, with the engine's close
 * limit, so an attempt can wait until no source of an event is open. It reports on the deployment's [scope] until the
 * deployment ends.
 */
class ReportsOpenSources(
    sources: OpenSources,
    scope: CoroutineScope,
) : EnginePart {
    init {
        val closeWithin = sources.closeWithin.inWholeNanoseconds
        scope.launch {
            sources.open.collect { open ->
                SourceWaits.PAPER.sources(
                    open.map { source -> SourceWaits.Open(source.source, source.event, source.keys.map { it.toString() }) },
                    closeWithin,
                )
            }
        }
    }
}
