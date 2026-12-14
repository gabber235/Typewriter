package com.typewritermc.loader.paper

import com.typewritermc.loader.EnabledPlugin
import com.typewritermc.loader.HostPlugins
import org.bukkit.event.EventHandler
import org.bukkit.event.EventPriority
import org.bukkit.event.Listener
import org.bukkit.event.server.PluginDisableEvent
import org.bukkit.event.server.PluginEnableEvent
import org.bukkit.plugin.Plugin
import org.bukkit.plugin.PluginManager

/** A plugin Paper has enabled, as values read on the server thread: its name and version, and its class loader. */
internal data class PresentPlugin(
    val plugin: EnabledPlugin,
    val classLoader: ClassLoader,
)

/**
 * The plugins Paper has enabled now. Bukkit's plugin state may be read only on the server thread, so this keeps a
 * snapshot of plain values that only the server thread writes: the plugins enabled when it is made, then each plugin
 * enable and disable event as Paper fires it. Presence reports read the snapshot from any thread and never ask Paper,
 * and a plugin enabled or disabled at runtime shows in the next report.
 */
class PaperHostPlugins internal constructor(
    present: List<PresentPlugin>,
) : HostPlugins,
    Listener {
    @Volatile
    private var byName: Map<String, PresentPlugin> = present.associateBy { it.plugin.name }

    internal fun enabled(plugin: PresentPlugin) {
        byName = byName + (plugin.plugin.name to plugin)
    }

    internal fun disabled(name: String) {
        byName = byName - name
    }

    @EventHandler(priority = EventPriority.MONITOR)
    fun onPluginEnable(event: PluginEnableEvent) = enabled(event.plugin.present)

    // Paper fires this before it marks the plugin disabled, so the plugin leaves the snapshot by name.
    @EventHandler(priority = EventPriority.MONITOR)
    fun onPluginDisable(event: PluginDisableEvent) = disabled(event.plugin.pluginMeta.name)

    override fun enabled(): List<EnabledPlugin> = byName.values.map { it.plugin }

    override fun classLoader(name: String): ClassLoader? = byName[name]?.classLoader

    companion object {
        /** The plugins [pluginManager] has enabled now. Call it on the server thread, then register the result as a listener. */
        fun of(pluginManager: PluginManager): PaperHostPlugins =
            PaperHostPlugins(pluginManager.plugins.filter { it.isEnabled }.map { it.present })
    }
}

private val Plugin.present: PresentPlugin
    get() = PresentPlugin(EnabledPlugin(pluginMeta.name, pluginMeta.version), javaClass.classLoader)
