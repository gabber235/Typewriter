package com.typewritermc.loader.runtime

import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.runtime.testing.EnabledHostPlugins
import com.typewritermc.loader.runtime.testing.PLUGIN_API_STAND_IN_PATH
import com.typewritermc.loader.runtime.testing.PluginApiStandIn
import com.typewritermc.loader.runtime.testing.classDirectory
import com.typewritermc.loader.runtime.testing.integrationsExtension
import com.typewritermc.loader.runtime.testing.pluginClassLoader
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe

val PluginBridgeTest by testSuite {
    val pluginClass = PluginApiStandIn::class.java.name
    val api = ClassLoader.getPlatformClassLoader()
    val engine = RuntimePlacement.PRIMARY_ENGINE

    test("runtime code reaches a plugin's classes and resources through that plugin's class loader when a loaded part uses it") {
        val vault = pluginClassLoader()
        val runtime =
            EnabledHostPlugins(mapOf("Vault" to vault))
                .runtimeClassLoader(
                    classDirectory(withStandIn = false),
                    api,
                    engine,
                    listOf(integrationsExtension(setOf("paper", "vault"))),
                )

        runtime.loadClass(pluginClass).classLoader shouldBe vault
        runtime.getResource(PLUGIN_API_STAND_IN_PATH) shouldBe vault.getResource(PLUGIN_API_STAND_IN_PATH)
    }

    test("a class and a resource both the runtime artifact and a plugin carry resolve from the runtime artifact") {
        val jar = classDirectory(withStandIn = true)
        val runtime =
            EnabledHostPlugins(mapOf("Vault" to pluginClassLoader()))
                .runtimeClassLoader(jar, api, engine, listOf(integrationsExtension(setOf("vault"))))

        runtime.loadClass(pluginClass).classLoader shouldBe runtime
        runtime.getResources(PLUGIN_API_STAND_IN_PATH).nextElement().toString() shouldBe "$jar$PLUGIN_API_STAND_IN_PATH"
    }

    test("runtime code does not reach a plugin no loaded part uses, even when the host enabled it") {
        val runtime =
            EnabledHostPlugins(mapOf("Vault" to pluginClassLoader()))
                .runtimeClassLoader(classDirectory(withStandIn = false), api, engine, listOf(integrationsExtension(setOf("paper"))))

        shouldThrow<ClassNotFoundException> { runtime.loadClass(pluginClass) }
    }

    test("a class the host API has resolves from the host API before the runtime artifact and any plugin") {
        val testClasses = requireNotNull(PluginApiStandIn::class.java.classLoader)
        val runtime =
            EnabledHostPlugins(mapOf("Vault" to pluginClassLoader()))
                .runtimeClassLoader(classDirectory(withStandIn = true), testClasses, engine, listOf(integrationsExtension(setOf("vault"))))

        runtime.loadClass(pluginClass).classLoader shouldBe testClasses
    }

    test("staging refuses a part whose plugin the host no longer enables, naming the part and the plugin") {
        shouldThrow<IllegalStateException> {
            EnabledHostPlugins(emptyMap())
                .runtimeClassLoader(classDirectory(withStandIn = false), api, engine, listOf(integrationsExtension(setOf("vault"))))
        }.message shouldBe "Source part vault of fixture:integrations needs the Vault plugin, which this host has not enabled."
    }
}
