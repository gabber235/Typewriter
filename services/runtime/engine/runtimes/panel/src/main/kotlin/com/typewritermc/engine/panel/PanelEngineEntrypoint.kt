package com.typewritermc.engine.panel

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.engine.authoring.FieldEdits
import com.typewritermc.engine.events.EventRuntime
import com.typewritermc.engine.runtime.EngineDeployment
import com.typewritermc.engine.session.SessionTimings
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.imprint.ImprintRuntimeEntrypoint
import com.typewritermc.loader.api.HostedRuntimeEntrypoint
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.loader.api.HostedRuntimeIdentity
import org.koin.dsl.bind
import org.koin.dsl.module

/** The parts of a panel engine, whose sessions are the panel tabs in its Realm, each a session of the tab's user. */
val panelModule =
    module {
        single { SessionTimings.PANEL }
        single { PresenceSessions(get<HostedRuntimeIdentity>().realmId, get(), get()) } bind OnlineSessions::class
        single { PresenceSessionsRegistrar(get(), get()) } bind RuntimeRegistrar::class
        single {
            EventGateway(
                get(),
                get(),
                get(),
                get<HostedRuntimeHost>().messaging,
                get<HostedRuntimeIdentity>().realmId,
                FieldEdits(
                    get<HostedRuntimeHost>().messaging,
                    get<HostedRuntimeIdentity>().realmId,
                    get<HostedRuntimeIdentity>().serviceId,
                    scope = get(),
                    work = get<HostedRuntimeHost>().work,
                ),
            )
        } bind RuntimeRegistrar::class
        single { ViewExposures(get(), live = getAll(), picks = getAll(), shapes = getAll()) }
        single { MemberNames(get<HostedRuntimeHost>().messaging, get<HostedRuntimeIdentity>().serviceId) }
        single { PlayerSharing(get(), get(), get(), get<EventRuntime>().graph) }
        single {
            EditorViews(
                get(),
                get(),
                get(),
                get(),
                get(),
                get(),
                get<EvidenceGateway>(),
                get<HostedRuntimeHost>().messaging,
                get<HostedRuntimeIdentity>().realmId,
                get(),
            )
        } bind RuntimeRegistrar::class
        single {
            EvidenceGateway(
                get(),
                get(),
                get<EventRuntime>().graph,
                get<HostedRuntimeHost>().messaging,
                get<HostedRuntimeIdentity>().realmId,
                get<HostedRuntimeIdentity>().serviceId,
            )
        } bind RuntimeRegistrar::class
    }

/** Stages a panel engine deployment. */
@ImprintRuntimeEntrypoint
class PanelEngineEntrypoint : HostedRuntimeEntrypoint by EngineDeployment(panelModule)
