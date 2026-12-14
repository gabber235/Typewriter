package com.typewritermc.loader.paper

import com.typewritermc.loader.EnabledPlugin
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import java.net.URLClassLoader

val PaperHostPluginsTest by testSuite {
    test("a plugin enabled since start is reported with its class loader, and a disabled one is reported with none") {
        val vault = PresentPlugin(EnabledPlugin("Vault", "1.7.3"), URLClassLoader(emptyArray()))
        val placeholders = PresentPlugin(EnabledPlugin("PlaceholderAPI", "2.11.6"), URLClassLoader(emptyArray()))
        val plugins = PaperHostPlugins(listOf(vault))

        plugins.enabled(placeholders)
        plugins.disabled("Vault")

        plugins.enabled() shouldBe listOf(placeholders.plugin)
        listOf("PlaceholderAPI", "Vault").map(plugins::classLoader) shouldBe listOf(placeholders.classLoader, null)
    }
}
