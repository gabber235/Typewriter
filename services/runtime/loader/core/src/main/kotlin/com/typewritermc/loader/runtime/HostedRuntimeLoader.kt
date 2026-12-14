package com.typewritermc.loader.runtime

import com.typewritermc.loader.HostPlugins
import com.typewritermc.loader.api.HostedDeploymentContext
import com.typewritermc.loader.api.HostedRuntimeEntrypoint
import com.typewritermc.loader.api.StagedHostedRuntime
import java.lang.reflect.Modifier
import java.net.URLClassLoader

/**
 * Stages a runtime from the resolved deployment context.
 *
 * Success transfers runtime and class loader ownership to the caller. Failure must release resources acquired
 * while staging.
 */
fun interface HostedRuntimeStager {
    suspend fun stage(context: HostedDeploymentContext): LoadedHostedRuntime
}

/**
 * Loads the manifest selected hosted entrypoint in a new URL class loader containing only the runtime artifact.
 *
 * The parent supplies shared API types first, then the runtime artifact its own classes, and only for a class the
 * artifact lacks, each Paper plugin a source part loaded here uses, found through [plugins]. So the runtime and the
 * extension code it loads reach the plugins they compiled against while Typewriter's own plugin declares none, and a
 * plugin's bundled library never replaces the engine's. Staging failure closes the loader with cleanup causes preserved; success
 * must be released through [LoadedHostedRuntime].
 */
class HostedRuntimeLoader(
    private val parentClassLoader: ClassLoader = HostedRuntimeEntrypoint::class.java.classLoader,
    private val plugins: HostPlugins = HostPlugins.None,
) : HostedRuntimeStager {
    override suspend fun stage(context: HostedDeploymentContext): LoadedHostedRuntime {
        val runtimeManifest = context.artifacts.runtimeArtifact.manifest
        val classLoader =
            plugins.runtimeClassLoader(
                context.artifacts.runtimeArtifact.path
                    .toUri()
                    .toURL(),
                parentClassLoader,
                context.identity.placement,
                context.artifacts.extensions,
            )
        try {
            val entrypointClass =
                Class.forName(
                    runtimeManifest.runtimeEntrypointClass,
                    false,
                    classLoader,
                )
            require(HostedRuntimeEntrypoint::class.java.isAssignableFrom(entrypointClass)) {
                "Hosted runtime entrypoint ${runtimeManifest.runtimeEntrypointClass} does not implement HostedRuntimeEntrypoint."
            }
            val constructor = entrypointClass.getDeclaredConstructor()
            require(Modifier.isPublic(constructor.modifiers)) {
                "Hosted runtime entrypoint ${runtimeManifest.runtimeEntrypointClass} requires a public zero argument constructor."
            }
            val entrypoint = constructor.newInstance() as HostedRuntimeEntrypoint
            return LoadedHostedRuntime(entrypoint.stage(context), classLoader)
        } catch (failure: Throwable) {
            runCatching { classLoader.close() }.exceptionOrNull()?.let(failure::addSuppressed)
            throw failure
        }
    }
}

/**
 * Owns the staged runtime and the class loader retaining its artifact code.
 *
 * Closure retains the class loader until runtime cleanup succeeds. Failed cleanup can be retried.
 */
class LoadedHostedRuntime internal constructor(
    val runtime: StagedHostedRuntime,
    private val classLoader: URLClassLoader,
) {
    private var runtimeClosed = false

    suspend fun close() {
        if (!runtimeClosed) {
            runtime.close()
            runtimeClosed = true
        }
        classLoader.close()
    }
}
