package com.typewritermc.loader.paper

import com.typewritermc.loader.EnabledPlugin
import com.typewritermc.loader.HostPlugins
import org.bukkit.plugin.PluginManager

/**
 * The plugins Paper's [pluginManager] has enabled now. Each read asks Paper again, so a plugin enabled or disabled at
 * runtime, or enabled after Typewriter, shows in the next presence answer and the Realm projects this host again.
 */
class PaperHostPlugins(
    private val pluginManager: PluginManager,
) : HostPlugins {
    override fun enabled(): List<EnabledPlugin> =
        pluginManager.plugins
            .filter { it.isEnabled }
            .map { EnabledPlugin(it.pluginMeta.name, it.pluginMeta.version) }

    override fun classLoader(name: String): ClassLoader? =
        pluginManager
            .getPlugin(name)
            ?.takeIf { it.isEnabled }
            ?.javaClass
            ?.classLoader
}
