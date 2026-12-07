package com.typewritermc.engine.runtime

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.engine.events.Chains
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.EventParts
import com.typewritermc.engine.events.EventRuntime
import com.typewritermc.engine.events.Holding
import com.typewritermc.engine.events.OpenSources
import com.typewritermc.engine.session.SessionKeeper
import com.typewritermc.engine.session.SessionTimings
import com.typewritermc.engine.session.sessionLeaseStore
import com.typewritermc.events.EnginePartDependencies
import com.typewritermc.events.EnginePartProvider
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.loader.api.HostedDeploymentContext
import com.typewritermc.services.libs.communicator.kv.Leases
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.SharingStarted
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
import skirout.editor.v1.type_catalog.PublicationId
import kotlin.reflect.KClass
import kotlin.time.Duration.Companion.seconds

/**
 * The Koin of one engine deployment: engine-core's parts, such as the engine's identity, its session keeping, its event
 * runtime and chains and its [CoroutineScope], together with the module its engine kind brings and the engine [parts]
 * its extensions declare. Every deployment has its own, so a reloaded engine leaves no class behind and two engines in
 * one process share nothing. Every single is built at once, so a missing dependency fails the deployment's start and
 * names the type; closing runs each single's close.
 */
internal class EngineWiring(
    context: HostedDeploymentContext,
    scope: CoroutineScope,
    kind: Module,
    parts: List<EnginePartProvider> = emptyList(),
) : AutoCloseable {
    val application: KoinApplication =
        koinApplication {
            allowOverride(false)
            modules(engineCoreModule(context, scope), enginePartModule(parts), kind)
            createEagerInstances()
        }

    /** The event runtime of this deployment, which each applied publication is handed to. */
    val events: EventRuntime get() = application.koin.get()

    /** Makes [content], compiled from [publication], what the event runtime runs, then reports it as applied. */
    fun apply(
        publication: PublicationId,
        content: EngineContent,
    ) {
        events.publish(content)
        application.koin.get<AppliedPublication>().applied(publication)
    }

    /** The activation work the engine kind declared, run with every activation of the deployment. */
    val registrars: List<RuntimeRegistrar> get() = application.koin.getAll<RuntimeRegistrar>()

    override fun close() = application.close()
}

private fun engineCoreModule(
    context: HostedDeploymentContext,
    scope: CoroutineScope,
) = module {
    // The deployment's lifetime: an engine kind part runs its work here, on the engine's dispatcher, and it ends with
    // the deployment.
    single { scope }
    single { context.identity }
    single { context.host }
    single { Engine(EngineId(requireNotNull(context.identity.engineId) { "An engine deployment needs the engine id its host assigned." })) }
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
                    parent = scope,
                    openTelemetry = context.host.openTelemetry,
                ),
            online = get(),
        )
    } onClose { it?.close() } bind Holding::class
    // Chains park until the engine kind's tick ends; an engine kind without ticks brings no TickEnds and starts them at once.
    single { AppliedPublication() }
    single { Chains(context.host.work, get(), getOrNull()) } onClose { it?.close() }
    single(createdAtStart = true) {
        EventRuntime(
            EventParts(handlers = getAll(), shapes = getAll(), sources = getAll(), live = getAll()),
            chains = get(),
            holding = get(),
            openTelemetry = context.host.openTelemetry,
            scope = get(),
            grace = DemandGrace(10.seconds),
        )
    } onClose { it?.close() } bind OpenSources::class
}

/**
 * One single per generated engine part, bound to every type it is asked for by, so handlers, shapes, sources and live
 * resolvers are found by their role. A part's constructor parameters come from this Koin; one it cannot provide fails
 * the start and names both types.
 */
private fun enginePartModule(parts: List<EnginePartProvider>) =
    module {
        parts.forEach { part ->
            single(named(part.type.java.name), createdAtStart = true) {
                val scope = this
                part.create(
                    object : EnginePartDependencies {
                        override fun <T : Any> get(type: KClass<T>): T =
                            scope.getOrNull(type, null, null)
                                ?: error("${part.type.simpleName} needs ${type.simpleName}, which this engine does not provide.")
                    },
                )
            } binds part.binds.toTypedArray()
        }
    }
