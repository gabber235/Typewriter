package com.typewritermc.loader.runtime

import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.runtime.testing.EnabledHostPlugins
import com.typewritermc.loader.runtime.testing.PluginApiStandIn
import com.typewritermc.loader.runtime.testing.integrationsExtension
import com.typewritermc.loader.runtime.testing.pluginClassLoader
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe

val PluginBridgeTest by testSuite {
    val pluginClass = PluginApiStandIn::class.java.name
    val api = ClassLoader.getPlatformClassLoader()
    val engine = RuntimePlacement.PRIMARY_ENGINE

    test("runtime code reaches a plugin's classes through that plugin's class loader when a loaded part uses it") {
        val vault = pluginClassLoader()
        val bridge = EnabledHostPlugins(mapOf("Vault" to vault)).bridge(api, engine, listOf(integrationsExtension(setOf("paper", "vault"))))

        bridge.loadClass(pluginClass).classLoader shouldBe vault
    }

    test("runtime code does not reach a plugin no loaded part uses, even when the host enabled it") {
        val bridge =
            EnabledHostPlugins(
                mapOf("Vault" to pluginClassLoader()),
            ).bridge(api, engine, listOf(integrationsExtension(setOf("paper"))))

        shouldThrow<ClassNotFoundException> { bridge.loadClass(pluginClass) }
    }

    test("a class the host API has resolves from the host API before any plugin") {
        val testClasses = requireNotNull(PluginApiStandIn::class.java.classLoader)
        val bridge =
            EnabledHostPlugins(
                mapOf("Vault" to pluginClassLoader()),
            ).bridge(testClasses, engine, listOf(integrationsExtension(setOf("vault"))))

        bridge.loadClass(pluginClass).classLoader shouldBe testClasses
    }

    test("staging refuses a part whose plugin the host no longer enables, naming the part and the plugin") {
        shouldThrow<IllegalStateException> {
            EnabledHostPlugins(emptyMap()).bridge(api, engine, listOf(integrationsExtension(setOf("vault"))))
        }.message shouldBe "Source part vault of fixture:integrations needs the Vault plugin, which this host has not enabled."
    }
}
