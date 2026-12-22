package com.typewritermc.engine.delivery

import java.util.UUID

/**
 * One run of an engine deployment. The engine keeps its id when it restarts; its [id] here changes, because what the
 * run remembers of earlier deliveries goes with it. Held sessions publish it, so a sender addresses one run.
 */
@JvmInline
value class EngineActivation(
    val id: String,
) {
    companion object {
        /** The activation of a run that starts now. */
        fun create(): EngineActivation = EngineActivation(UUID.randomUUID().toString())
    }
}
