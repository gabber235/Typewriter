package com.typewritermc.engine.runtime

import com.typewritermc.loader.api.work.RuntimeWork
import com.typewritermc.loader.api.work.countedIn
import com.typewritermc.services.libs.telemetry.ErrorSlug
import com.typewritermc.services.libs.telemetry.EventProjection
import com.typewritermc.services.libs.telemetry.LogSeverity
import com.typewritermc.services.libs.telemetry.ServiceTelemetry
import com.typewritermc.services.libs.telemetry.mainSpanBlocking
import io.opentelemetry.context.Context
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers

/**
 * The scope of one engine deployment. Every task of the engine runs on its one dispatcher, which counts each task in
 * [work] from its dispatch until it ran, for the subjects of the coroutine it continues: whatever the engine does
 * between two suspensions is in flight work of its host, and whatever it awaits counts where it waits (the host's
 * messaging and shared artifacts). A task counts as running work, or as a stimulus when its coroutine delivers one
 * ([com.typewritermc.loader.api.work.DeliversStimulus]); coroutines launched on this scope do not inherit that, so
 * the reactions a stimulus causes count as running work.
 *
 * Work in the scope that throws fails the whole scope. The failure, with its stack trace, goes to [telemetry] as an
 * error, and the deployment then reports itself unhealthy with that cause ([ReloadableEngineRuntime]), so the failure
 * is handled there and never left to the global handler alone.
 */
internal fun engineScope(
    work: RuntimeWork,
    telemetry: ServiceTelemetry,
): CoroutineScope = CoroutineScope(Dispatchers.Default.countedIn(work, "engine task") + reportedTo(telemetry))

private val scopeFailedSlug = ErrorSlug.of("engine-deployment-scope-failed")

/** Records the failure that failed a deployment scope, with its stack trace; its health reports it to the host. */
private fun reportedTo(telemetry: ServiceTelemetry) =
    CoroutineExceptionHandler { _, failure ->
        telemetry.mainSpanBlocking(
            name = "engine.deployment.scope",
            unhandledFailureSlug = scopeFailedSlug,
            parent = Context.root(),
        ) { main ->
            main.annotate { operationOutcome("failed") }
            main.event(
                name = "operation.failed",
                projection = EventProjection.log(LogSeverity.ERROR, "Engine deployment scope failed"),
            ) {
                attribute("exception.slug", scopeFailedSlug.value)
                exception(failure)
            }
        }
    }
