package com.typewritermc.testing.gamebridge

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.paper.PaperEvents
import com.typewritermc.engine.stored.EngineStoredData
import com.typewritermc.events.EnginePart
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.playtest.plugin.PlayerWipeEvent
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Refused
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import skirout.editor.v1.stored.PurgeKind
import java.util.concurrent.CompletableFuture

/**
 * The game harness waits for prior player work and the realm's own wipe before acknowledging its wipe. A reset would leave
 * what a requirement keeps for the next test.
 */
class WipeStoredPlayers(
    private val paper: PaperEvents,
    private val stored: EngineStoredData,
    private val host: HostedRuntimeHost,
) : EnginePart,
    RuntimeRegistrar {
    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.own(
            paper.listen(PlayerWipeEvent::class) { event ->
                val player = Protagonist(PrincipalId(PrincipalId.MINECRAFT, event.player.uniqueId.toString()))
                val subjects = setOf(WorkSubject(player.principal.kind, player.principal.id))
                val complete = CompletableFuture<Void>()
                event.await(complete)
                val task =
                    scope.coroutineScope.launch(Dispatchers.IO + WorkSubjects(subjects)) {
                        try {
                            host.work.awaitIdle(subjects)
                            stored.awaitAdmission(player)
                            when (val decision = stored.purge(player, PurgeKind.WIPE)) {
                                Committed -> {
                                    host.work.awaitIdle(subjects)
                                    complete.complete(null)
                                }

                                is Refused -> {
                                    complete.completeExceptionally(IllegalStateException(decision.message))
                                }
                            }
                        } catch (cancelled: CancellationException) {
                            complete.completeExceptionally(cancelled)
                            throw cancelled
                        } catch (
                            @Suppress("TooGenericExceptionCaught") failure: Exception,
                        ) {
                            complete.completeExceptionally(failure)
                        }
                    }
                task.invokeOnCompletion { failure -> if (failure != null) complete.completeExceptionally(failure) }
            },
        )
    }
}
