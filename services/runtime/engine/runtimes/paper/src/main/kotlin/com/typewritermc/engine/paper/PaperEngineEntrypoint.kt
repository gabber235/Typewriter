package com.typewritermc.engine.paper

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.engine.events.TickEnds
import com.typewritermc.engine.paper.item.PaperItems
import com.typewritermc.engine.paper.item.PaperStacks
import com.typewritermc.engine.runtime.EngineDeployment
import com.typewritermc.engine.session.SessionTimings
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.imprint.ImprintRuntimeEntrypoint
import com.typewritermc.loader.api.HostedRuntimeEntrypoint
import com.typewritermc.loader.paper.TypewriterLoaderPlugin
import org.bukkit.plugin.Plugin
import org.bukkit.plugin.java.JavaPlugin
import org.koin.dsl.bind
import org.koin.dsl.binds
import org.koin.dsl.module
import org.koin.dsl.onClose

/**
 * The parts of a Paper engine. Paper engine code loads outside Paper's plugin system, so the loader's plugin object is
 * the one Paper handle, and every part that needs it receives it through its constructor.
 */
val paperModule =
    module {
        single<Plugin> { JavaPlugin.getPlugin(TypewriterLoaderPlugin::class.java) }
        single { SessionTimings.MINECRAFT }
        single { SessionListener(get()) } binds arrayOf(OnlineSessions::class, RuntimeRegistrar::class)
        single { PaperEvents(get()) } onClose { it?.close() }
        single { PaperTickEnds(get()) } bind TickEnds::class
        single { PaperOwnWorlds(get()) } bind RuntimeRegistrar::class
        single { PaperOwnBodies(get(), get()) } bind RuntimeRegistrar::class
        single { PaperOwnHotbars(get(), get()) } bind RuntimeRegistrar::class
        // Both forget in the tick of the reload, so no later look at an item mixes in what one kept from before it.
        single { PaperItems(get<Plugin>().server, getAll()).also { get<PaperEvents>().onReload(it::forgetDefaults) } }
        single { PaperStacks(get<PaperItems>()).also { get<PaperEvents>().onReload(it::forget) } }
    }

/** Stages a Paper engine deployment. */
@ImprintRuntimeEntrypoint
class PaperEngineEntrypoint : HostedRuntimeEntrypoint by EngineDeployment(paperModule)
