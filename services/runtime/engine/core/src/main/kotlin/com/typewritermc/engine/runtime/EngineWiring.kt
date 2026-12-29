package com.typewritermc.engine.runtime

import com.typewritermc.authoring.RealmAuthoring
import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.engine.authoring.AuthoringConnection
import com.typewritermc.engine.authoring.RoutedAuthoring
import com.typewritermc.engine.delivery.EngineActivation
import com.typewritermc.engine.delivery.EngineDelivery
import com.typewritermc.engine.events.Chains
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EventParts
import com.typewritermc.engine.events.EventRuntime
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.ValueParts
import com.typewritermc.engine.evidence.EngineEvidence
import com.typewritermc.engine.evidence.EvidenceInbox
import com.typewritermc.engine.observation.EngineObservation
import com.typewritermc.engine.observation.Observations
import com.typewritermc.engine.session.SessionKeeper
import com.typewritermc.engine.session.SessionTimings
import com.typewritermc.engine.session.sessionLeaseStore
import com.typewritermc.engine.stored.EngineStoredData
import com.typewritermc.engine.stored.ReportRealm
import com.typewritermc.engine.stored.ServerReports
import com.typewritermc.events.EnginePartProvider
import com.typewritermc.events.EngineParts
import com.typewritermc.events.LiveRuleHost
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.RuleResultRegistration
import com.typewritermc.events.RuleResults
import com.typewritermc.evidence.Inspections
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.loader.api.HostedDeploymentContext
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.services.libs.communicator.kv.Leases
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.engineRun
import com.typewritermc.types.NativeBindingRegistry
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import org.koin.core.KoinApplication
import org.koin.core.module.Module
import org.koin.core.qualifier.named
import org.koin.dsl.bind
import org.koin.dsl.binds
import org.koin.dsl.koinApplication
import org.koin.dsl.module
import org.koin.dsl.onClose
import skirout.editor.v1.watch.ContentReport
import kotlin.time.Duration.Companion.seconds

/**
 * The Koin of one engine deployment: engine-core's parts, such as the engine's identity, its session keeping, its event
 * runtime and chains and its [CoroutineScope], together with the module its engine kind brings and the engine [parts]
 * its extensions declare. Every deployment has its own, so a reloaded engine leaves no class behind and two engines in
 * one process share nothing. Every single is built at once, so a missing dependency fails the deployment's start and
 * names the type; closing runs each single's close.
 *
 * The [eventCodec] also reads the events this engine only sends to others, which [codec] may not know.
 */
@Suppress("LongParameterList") // The deployment, and one independent input for each thing it wires.
internal class EngineWiring(
    context: HostedDeploymentContext,
    scope: CoroutineScope,
    codec: StoredCodec,
    bindings: NativeBindingRegistry,
    kind: Module,
    parts: List<EnginePartProvider> = emptyList(),
    eventCodec: StoredCodec = codec,
) : AutoCloseable {
    val application: KoinApplication =
        koinApplication(createEagerInstances = false) {
            allowOverride(false)
            modules(engineCoreModule(context, scope, codec, eventCodec, bindings), enginePartModule(parts), kind)
        }.also { app ->
            runCatching { app.createEagerInstances() }.onFailure { failure ->
                runCatching { app.close() }.exceptionOrNull()?.let(failure::addSuppressed)
                throw failure
            }
        }

    /** The event runtime of this deployment, which each applied publication is handed to. */
    val events: EventRuntime get() = application.koin.get()

    /** How this deployment follows the Realm's selected publication; an engine part may watch its health. */
    val contentDelivery: EngineContentDelivery get() = application.koin.get()

    /** Stored persistence is acquired by activation, after the previous deployment quiesced. */
    val stored: EngineStoredData get() = application.koin.get()

    /** Core services start before extensions and the engine kind, once the previous deployment has quiesced. */
    val coreRegistrars: List<RuntimeRegistrar>
        get() =
            with(application.koin) {
                listOf(stored, get<ServerReports>(), get<EngineDelivery>(), get<EngineObservation>(), get<EvidenceInbox>())
            }

    /** The activation work the engine kind declared, run with every activation of the deployment. */
    val registrars: List<RuntimeRegistrar> get() = application.koin.getAll<RuntimeRegistrar>()

    override fun close() = application.close()
}

private fun engineCoreModule(
    context: HostedDeploymentContext,
    scope: CoroutineScope,
    codec: StoredCodec,
    eventCodec: StoredCodec,
    bindings: NativeBindingRegistry,
) = module {
    // The deployment's lifetime: an engine kind part runs its work here, on the engine's dispatcher, and it ends with
    // the deployment.
    single { scope }
    single { context.identity }
    single<EngineContentDelivery> { MessagingEngineContentDelivery(context.host, context.identity.realmId, scope) }
    single { context.host }
    single { codec }
    single { Engine(EngineId(requireNotNull(context.identity.engineId) { "An engine deployment needs the engine id its host assigned." })) }
    single { EngineActivation.create() }
    // What this run did, which its event runtime tells and whoever its parts permit may read.
    single { EngineEvidence(OccurrenceSource.Service(context.identity.serviceId), get(), getAll()) } bind Inspections::class
    single(createdAtStart = true) {
        SessionKeeper(
            engine = get(),
            leases =
                Leases(
                    holder = get<Engine>().id,
                    store =
                        sessionLeaseStore(
                            context.host.messaging.map { it?.buckets }.stateIn(
                                scope,
                                SharingStarted.Eagerly,
                                context.host.messaging.value
                                    ?.buckets,
                            ),
                            context.identity.realmId,
                        ),
                    timings = get<SessionTimings>().lease,
                    activation = get<EngineActivation>().id,
                    parent = scope,
                    openTelemetry = context.host.openTelemetry,
                ),
            online = get(),
        )
    } onClose { it?.close() } bind Holding::class
    single(createdAtStart = true) {
        EngineDelivery(
            activation = get(),
            holding = get(),
            codec = eventCodec,
            messaging = context.host.messaging,
            realm = context.identity.realmId,
            service = context.identity.serviceId,
            scope = scope,
            work = context.host.work,
            exposed = getAll(),
        )
    }
    single(createdAtStart = true) {
        EngineObservation(
            activation = get(),
            holding = get(),
            codec = codec,
            messaging = context.host.messaging,
            realm = context.identity.realmId,
            service = context.identity.serviceId,
            scope = scope,
            shared = getAll(),
            sources = getAll(),
            content = get<EngineContentDelivery>().reports(scope),
            openTelemetry = context.host.openTelemetry,
        )
    } onClose { it?.close() } bind Observations::class
    single(createdAtStart = true) { EngineStoredData(context, scope, get(), codec) }
    single {
        val engine = get<Engine>()
        val stored = get<EngineStoredData>()
        ServerReports(
            engine,
            run = get<EngineActivation>().id,
            realm =
                ReportRealm(
                    lifetimes = flow { emitAll(stored.lifetimes(engine)) },
                    ready = stored.values.map { it.ready },
                    submissions = stored,
                    currentRun = { stored.read(engineRun(engine))?.run },
                ),
            reporters = getAll(),
        )
    }
    single<RealmAuthoring> {
        val connections = context.host.messaging.map { it?.authoring() }
        RoutedAuthoring(
            connections =
                connections.stateIn(
                    scope,
                    SharingStarted.Eagerly,
                    context.host.messaging.value
                        ?.authoring(),
                ),
            realmId = context.identity.realmId,
            serviceId = context.identity.serviceId,
            bindings = bindings,
            scope = scope,
        )
    }
    // Chains park until the engine kind's tick ends; an engine kind without ticks brings no TickEnds and starts them at once.
    single {
        Chains(context.host.work, CoroutineScope(scope.coroutineContext + get<EngineStoredData>()), getOrNull())
    } onClose { it?.close() }
    single { RuleResults(rules = getAll(), policies = getAll()) }
    single<RuleResultRegistration>(createdAtStart = true) { get<RuleResults>().install(hosts = getAll()) } onClose { it?.close() }
    single(createdAtStart = true) {
        EventRuntime(
            EventParts(
                handlers = getAll(),
                shapes = getAll(),
                sources = getAll(),
                providers = getAll<RuleProvider>() + get<RuleResultRegistration>().providers,
                values = ValueParts(getAll(), getAll(), getAll(), derived = get<RuleResults>().forHost(LiveRuleHost::class)),
            ),
            chains = get(),
            holding = get(),
            openTelemetry = context.host.openTelemetry,
            scope = get(),
            grace = DemandGrace(10.seconds),
            ticks = getOrNull(),
            stored = get(),
            delivery = get(),
            observation = get(),
            evidence = get(),
        )
    } onClose { it?.close() }
    single {
        EvidenceInbox(get(), get(), get<EventRuntime>().graph, context.host.messaging, context.identity.realmId)
    }
}

/** How far this engine is, as it tells the others. */
private fun EngineContentDelivery.reports(scope: CoroutineScope): StateFlow<ContentReport> =
    health.map { it.report() }.stateIn(scope, SharingStarted.Eagerly, health.value.report())

private fun EngineContentDeliveryHealth.report(): ContentReport =
    when (this) {
        EngineContentDeliveryHealth.Idle -> ContentReport.IDLE
        EngineContentDeliveryHealth.Watching -> ContentReport.WAITING
        is EngineContentDeliveryHealth.Active -> ContentReport.ActiveWrapper(publication)
        is EngineContentDeliveryHealth.Failed -> ContentReport.FailedWrapper(message)
    }

private fun HostedMessagingSession.authoring() = AuthoringConnection(organizationId, communicator)

/**
 * Each generated part is bound to its roles. The shared owner resolves part dependencies and closes their instances.
 * Host services come from this deployment's Koin.
 */
private fun enginePartModule(parts: List<EnginePartProvider>) =
    module {
        single(createdAtStart = true) {
            val services = this
            EngineParts(parts) { type -> services.getOrNull(type, null, null) }
        } onClose { it?.close() }
        parts.forEach { part ->
            single(named(part.type.java.name), createdAtStart = true) {
                get<EngineParts>().part(part)
            } binds part.binds.toTypedArray()
        }
    }
