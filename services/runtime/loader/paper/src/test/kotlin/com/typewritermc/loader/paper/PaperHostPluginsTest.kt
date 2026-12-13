package com.typewritermc.loader.paper

import com.typewritermc.loader.EnabledPlugin
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.net.URLClassLoader

val PaperHostPluginsTest by testSuite {
    test("a read from another thread sees each plugin Paper enabled or disabled on the server thread since start") {
        val vault = PresentPlugin(EnabledPlugin("Vault", "1.7.3"), URLClassLoader(emptyArray()))
        val placeholders = PresentPlugin(EnabledPlugin("PlaceholderAPI", "2.11.6"), URLClassLoader(emptyArray()))
        val plugins = PaperHostPlugins(listOf(vault))

        plugins.enabled(placeholders)
        plugins.disabled("Vault")

        withContext(Dispatchers.Default) {
            plugins.enabled() to listOf("PlaceholderAPI", "Vault").map(plugins::classLoader)
        } shouldBe (listOf(placeholders.plugin) to listOf(placeholders.classLoader, null))
    }
}
