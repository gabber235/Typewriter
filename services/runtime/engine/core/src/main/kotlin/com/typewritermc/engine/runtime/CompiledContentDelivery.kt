package com.typewritermc.engine.runtime

import com.typewritermc.engine.LoadedPublishedContent
import com.typewritermc.engine.requireValid
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.loader.api.work.DeliversStimulus
import com.typewritermc.loader.api.work.WorkItem
import com.typewritermc.loader.api.work.WorkKind
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.authoringCompiledChanged
import com.typewritermc.protocol.transport.generated.authoringCompiledQuery
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.services.libs.communicator.router.RouterResult
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.yield
import skirout.editor.v1.compiled_content.PublishedContent
import skirout.editor.v1.compiled_content.QueryPublishedContentRequest
import skirout.editor.v1.compiled_content.QueryPublishedContentResponse
import skirout.editor.v1.type_catalog.PublicationId
import java.util.concurrent.ConcurrentLinkedQueue
import kotlin.time.Duration.Companion.seconds

/**
 * Owns delivery work for one engine activation and serializes calls to its application callback.
 *
 * Start belongs to activation; stop must retire delivery before activation resources are released. Delivery
 * health describes synchronization with published content separately from the hosted runtime lifecycle.
 */
interface EngineContentDelivery {
    val health: StateFlow<EngineContentDeliveryHealth>

    fun start(apply: suspend (LoadedPublishedContent) -> Unit)

    suspend fun stop()
}

sealed interface EngineContentDeliveryHealth {
    data object Idle : EngineContentDeliveryHealth

    data object Watching : EngineContentDeliveryHealth

    data class Active(
        val publication: PublicationId,
    ) : EngineContentDeliveryHealth

    data class Failed(
        val message: String,
    ) : EngineContentDeliveryHealth
}

/**
 * Keeps an engine synchronized with the Realm selected publication through one worker per active session.
 *
 * Change events are conflated hints to refetch the current descriptor, never commands to apply event payloads.
 * The worker also fetches after session replacement and every thirty seconds, verifies referenced blobs,
 * and awaits application before fetching again. Ordinary fetch or application failures retry after one second;
 * stopping cancels and joins the worker before returning.
 */
class MessagingEngineContentDelivery(
    private val host: HostedRuntimeHost,
    private val realmId: String,
    private val scope: CoroutineScope,
) : EngineContentDelivery {
    private val source = BlobCompiledArtifactSource(host.sharedArtifacts)
    private val mutableHealth = MutableStateFlow<EngineContentDeliveryHealth>(EngineContentDeliveryHealth.Idle)
    override val health: StateFlow<EngineContentDeliveryHealth> = mutableHealth
    private var worker: Job? = null

    override fun start(apply: suspend (LoadedPublishedContent) -> Unit) {
        check(worker == null) { "Compiled content delivery is already active" }
        worker =
            scope.launch {
                host.messaging.collectLatest { session ->
                    if (session == null) {
                        mutableHealth.value = EngineContentDeliveryHealth.Idle
                        return@collectLatest
                    }
                    while (currentCoroutineContext().isActive) {
                        try {
                            deliverSession(session, apply)
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (failure: Exception) {
                            mutableHealth.value =
                                EngineContentDeliveryHealth.Failed(
                                    failure.message ?: "Compiled content delivery failed",
                                )
                            // A retry after a reported failure: the health already names it, so the wait is not work.
                            @Suppress("ForbiddenMethodCall/engineWaits")
                            delay(CONTENT_DELIVERY_RETRY_DELAY)
                        }
                    }
                }
            }
    }

    private suspend fun fetchAndApply(
        session: HostedMessagingSession,
        address: RealmRouteScope,
        apply: suspend (LoadedPublishedContent) -> Unit,
    ) {
        val content = fetchPublishedContent(session.communicator, address) ?: return
        apply(source.load(content))
        mutableHealth.value = EngineContentDeliveryHealth.Active(content.publication)
    }

    override suspend fun stop() {
        worker?.cancelAndJoin()
        worker = null
        mutableHealth.value = EngineContentDeliveryHealth.Idle
    }

    private suspend fun deliverSession(
        session: HostedMessagingSession,
        apply: suspend (LoadedPublishedContent) -> Unit,
    ) = coroutineScope {
        val address =
            RealmRouteScope(
                organizationId = session.organizationId,
                realmId = realmId,
            )
        val hints = Channel<Unit>(Channel.CONFLATED)
        // Each change notice is a stimulus of every subject from its arrival until the pass after it applied what it
        // announced, so a stepped game runs no tick its windows count while the new content is on its way.
        val notices = ConcurrentLinkedQueue<WorkItem>()
        val router =
            session.communicator.createRouter(
                communicatorRoutes {
                    eventAt(address.authoringCompiledChanged, address) {
                        notices += host.work.begin("content notice", null, WorkKind.Stimulus)
                        hints.trySend(Unit)
                    }
                },
                this,
            )
        var primary: Throwable? = null
        try {
            router.start().requireDeliverySuccess("subscribe")
            while (currentCoroutineContext().isActive) {
                mutableHealth.value = EngineContentDeliveryHealth.Watching
                // Every pass is a content apply, whatever woke it, and answers the notices that arrived before it began. A
                // notice that arrives during this fetch may announce content it missed, so it waits for the next one.
                val applying = host.work.begin("content apply", null, WorkKind.Stimulus)
                delivering(listOf(applying) + generateSequence { notices.poll() }) { fetchAndApply(session, address, apply) }
                // Waits for an inbound hint, with a wall clock fallback; no tick caused the wait.
                @Suppress("ForbiddenMethodCall/engineWaits")
                withTimeoutOrNull(30.seconds) { hints.receive() }
            }
        } catch (failure: Throwable) {
            primary = failure
            throw failure
        } finally {
            try {
                withContext(NonCancellable) {
                    router.stop().requireDeliverySuccess("unsubscribe")
                }
            } catch (cleanup: Throwable) {
                val original = primary
                if (cleanup !is Exception || cleanup is CancellationException) {
                    if (original != null && original !== cleanup) cleanup.addSuppressed(original)
                    throw cleanup
                }
                if (original == null) throw cleanup
                if (original !== cleanup) original.addSuppressed(cleanup)
            } finally {
                hints.close()
                generateSequence { notices.poll() }.forEach { it.end() }
            }
        }
    }
}

/**
 * Delivers the stimulus of [items], a content apply and the notices it answers: runs [block] as work of that stimulus,
 * then ends each item however it ends. The block carries [DeliversStimulus], so every engine task and outbound
 * operation of it and its children counts as the stimulus, with the stimulus limit; work it launches on the engine's
 * scope, such as the reactions to the content, does not carry it.
 */
private suspend fun delivering(
    items: List<WorkItem>,
    block: suspend () -> Unit,
) {
    try {
        withContext(DeliversStimulus) {
            // Enters through a dispatch, so even the block's first task begins as a task of the stimulus.
            yield()
            block()
        }
    } finally {
        items.forEach { it.end() }
    }
}

/** How long delivery waits after a failed attempt before it subscribes and queries again. */
internal val CONTENT_DELIVERY_RETRY_DELAY = 1.seconds

private fun RouterResult.requireDeliverySuccess(operation: String) {
    if (this is RouterResult.Failure) {
        throw IllegalStateException("Compiled content $operation failed", error.cause)
    }
}

/**
 * Fetches the descriptor of the selected publication, or null before any publication is selected.
 *
 * Transport failures, including replies the transport could not deliver complete, and internal error responses
 * throw, so the delivery worker retries after one second.
 */
internal suspend fun fetchPublishedContent(
    communicator: Communicator,
    address: RealmRouteScope,
): PublishedContent? =
    when (val result = communicator.request(address.authoringCompiledQuery, address, QueryPublishedContentRequest())) {
        is CommunicationResult.Failure -> {
            throw result.error.cause ?: IllegalStateException("Published content query failed")
        }

        is CommunicationResult.Success -> {
            when (val response = result.value) {
                is QueryPublishedContentResponse.ContentWrapper -> response.value.requireValid()
                is QueryPublishedContentResponse.AbsentWrapper -> null
                else -> error("Published content is unavailable")
            }
        }
    }
