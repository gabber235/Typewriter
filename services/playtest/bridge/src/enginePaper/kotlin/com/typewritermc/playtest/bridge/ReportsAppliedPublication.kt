package com.typewritermc.playtest.bridge

import com.typewritermc.engine.runtime.AppliedPublication
import com.typewritermc.events.EnginePart
import com.typewritermc.playtest.plugin.AppliedPublications
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch

/**
 * Reports each publication this engine deployment runs to the Playtest plugin, which pushes it to the game pool, so
 * an attempt that wrote content knows when it runs here. It reports on the deployment's [scope] until the deployment
 * ends.
 */
class ReportsAppliedPublication(
    applied: AppliedPublication,
    scope: CoroutineScope,
) : EnginePart {
    init {
        scope.launch { applied.publication.filterNotNull().collect { AppliedPublications.PAPER.applied(it.value) } }
    }
}
