package com.typewritermc.testing.gamebridge

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.events.EventRuntime
import com.typewritermc.engine.stored.EngineStoredData
import com.typewritermc.events.EnginePart
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.launch
import java.nio.file.Path

/** Acknowledges stored game gates only after the engine has refreshed their dependent content. */
class ReportsStoredValues(
    private val stored: EngineStoredData,
    private val runtime: EventRuntime,
) : EnginePart,
    RuntimeRegistrar {
    context(scope: RuntimeScope)
    override suspend fun register() {
        val file = System.getenv(STORED_VALUES_FILE) ?: return
        val log = StoredBooleanLog(Path.of(file))
        scope.coroutineScope.launch {
            stored.values.collect { view ->
                val values = runtime.graph.state.content.values ?: return@collect
                log.applied(StoredCodec(values.catalog, values.bindings), view)
            }
        }
    }
}

const val STORED_VALUES_FILE = "TYPEWRITER_STORED_VALUES_FILE"
