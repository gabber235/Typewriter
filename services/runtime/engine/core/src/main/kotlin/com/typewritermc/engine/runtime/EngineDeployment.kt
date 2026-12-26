package com.typewritermc.engine.runtime

import com.typewritermc.discovery.CatalogAssemblyContext
import com.typewritermc.discovery.CollectedDynamics
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.DescribedProviders
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.GeneratedProviderLoader
import com.typewritermc.discovery.assemble
import com.typewritermc.engine.events.CompiledContent
import com.typewritermc.engine.events.PublishedChains
import com.typewritermc.engine.values.EngineFormulas
import com.typewritermc.engine.values.PublishedValues
import com.typewritermc.formula.chain.PublishedOutputs
import com.typewritermc.loader.api.HostedDeploymentContext
import com.typewritermc.loader.api.HostedRuntimeEntrypoint
import com.typewritermc.loader.api.RuntimePlacement
import com.typewritermc.loader.api.StagedHostedRuntime
import com.typewritermc.services.libs.telemetry.serviceTelemetry
import com.typewritermc.stored.StoredCodec
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.cancel
import org.koin.core.module.Module
import skirout.editor.v1.type_catalog.CatalogGeneration
import java.util.logging.Level
import java.util.logging.Logger

/**
 * Stages one deployment of an engine kind. Each engine kind declares its runtime entrypoint by delegating here with
 * the Koin module of its own parts:
 *
 * ```kotlin
 * @ImprintRuntimeEntrypoint
 * class PaperEngineEntrypoint : HostedRuntimeEntrypoint by EngineDeployment(paperModule)
 * ```
 *
 * The deployment's Koin joins engine-core's parts with [kind]'s and closes with the runtime; the registrars it holds run
 * with every activation after the discovered ones.
 */
class EngineDeployment(
    private val kind: Module,
) : HostedRuntimeEntrypoint {
    override suspend fun stage(context: HostedDeploymentContext): StagedHostedRuntime {
        val implementation = requireNotNull(context.engineImplementation) { "Engine runtime implementation is missing." }
        require(implementation.placement == context.identity.placement) {
            "Engine runtime implementation placement does not match the hosted runtime."
        }
        val artifacts = context.providerArtifacts()
        val deployment =
            GeneratedProviderLoader().load(
                artifacts = artifacts,
                facts = DeploymentFacts(context.facts),
                domain = DiscoveryDomains.Execution,
                acceptedKinds = EXECUTION_CATALOG_KINDS + GeneratedProviderKind.Registrar + GeneratedProviderKind.EnginePart,
                parentClassLoader = requireNotNull(javaClass.classLoader),
            )
        val deploymentScope = engineScope(context.host.work, context.host.openTelemetry.serviceTelemetry("engine"))
        var wiring: EngineWiring? = null
        return try {
            val providers = deployment.providers
            val running = artifacts.filter { it.runningSourceParts?.isEmpty() != true }
            val assembly =
                providers.contributions.assemble(
                    CatalogAssemblyContext(CatalogGeneration(value = executionCatalogIdentity(running))),
                )
            // Only events cross to another engine. Content and values keep to what this engine runs.
            val events =
                if (providers.described == DescribedProviders()) {
                    assembly
                } else {
                    (providers.contributions + providers.described.contributions).assemble(
                        CatalogAssemblyContext(CatalogGeneration(value = executionCatalogIdentity(artifacts))),
                    )
                }
            events.dynamics.reportFailures(log)
            val engine =
                EngineWiring(
                    context,
                    deploymentScope,
                    StoredCodec(assembly.checked, assembly.bindings),
                    assembly.bindings,
                    kind,
                    providers.engineParts + providers.described.engineParts.mapNotNull { it.asEventDescription() },
                    eventCodec = StoredCodec(events.checked, events.bindings),
                ).also {
                    wiring =
                        it
                }
            val formulas = EngineFormulas.of(assembly)
            val primary = context.identity.placement == RuntimePlacement.PRIMARY_ENGINE
            var leftOut = emptySet<LeftOutContent>()
            val runtime =
                ReloadableEngineRuntime(
                    deployment = deployment,
                    registrars = engine.coreRegistrars + deployment.providers.registrars.map { it.registrar } + engine.registrars,
                    parentScope = deploymentScope,
                    // Only a primary engine runs the compiled content of its own implementation.
                    requiredImplementation = implementation.fingerprint().takeIf { primary },
                    contentGateway =
                        ResourceGraphContentGateway(
                            assembly.checked,
                            assembly.bindings,
                            assembly.relations,
                            if (primary) ContentSupport.COMPLETE else ContentSupport.PER_BOOK,
                        ) { admitted ->
                            (admitted.leftOut - leftOut).report(log)
                            leftOut = admitted.leftOut.toSet()
                            val chains =
                                PublishedChains(admitted.graph, assembly.dynamics.chains, admitted.catalog, admitted.bindings)
                            engine.events.publish(
                                CompiledContent(
                                    admitted.graph,
                                    admitted.values(formulas, assembly.configurationUses, chains.available),
                                    chains,
                                    admitted.publication.value,
                                ),
                            )
                        },
                    contentDelivery = engine.contentDelivery,
                )
            ScopedEngineRuntime(runtime, engine, deploymentScope)
        } catch (failure: Throwable) {
            runCatching { wiring?.close() }.exceptionOrNull()?.let(failure::addSuppressed)
            deploymentScope.cancel()
            runCatching { deployment.close() }.exceptionOrNull()?.let(failure::addSuppressed)
            throw failure
        }
    }
}

/** Owns the Koin and the coroutine scope of one staged engine deployment and closes both after final closure. */
private class ScopedEngineRuntime(
    private val runtime: ReloadableEngineRuntime,
    private val wiring: EngineWiring,
    private val scope: CoroutineScope,
) : StagedHostedRuntime by runtime {
    override suspend fun close() {
        try {
            runtime.close()
        } finally {
            try {
                wiring.close()
            } finally {
                scope.cancel()
            }
        }
    }
}

private val log: Logger = Logger.getLogger(EngineDeployment::class.java.name)

/**
 * Logs each registration load dropped. The realm shows the same failures to creators, but an engine can hold other
 * extensions than the realm that publishes to it, and its rules then fail far from the registration that is missing.
 */
internal fun CollectedDynamics.reportFailures(log: Logger) =
    failures.forEach { failure ->
        val owned = failure.provider
        val provider = "${owned.provider::class.java.name} of ${owned.origin.artifact.value}"
        log.log(Level.WARNING, "Dropped a registration of $provider: ${failure.cause.message} (${failure.code})", failure.cause)
    }

private fun executionCatalogIdentity(artifacts: List<GeneratedProviderArtifact>): String =
    artifacts.joinToString(separator = ",") { it.artifact.value }

/**
 * Catalog contributions required by every engine reader, including publication fixtures. The engine's types must be
 * declared as the realm declares them, dynamic providers included, since those say which type parameters are derived.
 */
val EXECUTION_CATALOG_KINDS =
    setOf(
        GeneratedProviderKind.Type,
        GeneratedProviderKind.NativeBinding,
        GeneratedProviderKind.Relation,
        GeneratedProviderKind.EndpointBindings,
        GeneratedProviderKind.Rules,
        GeneratedProviderKind.ConfigurationUse,
        GeneratedProviderKind.Formula,
        GeneratedProviderKind.Dynamic,
    )

/**
 * The values of this publication, as the engine graph reads them, with what formulas call and name ([formulas]) and the
 * [outputs] chains carry through it.
 */
private fun AdmittedPublication.values(
    formulas: EngineFormulas,
    uses: List<com.typewritermc.discovery.OwnedConfigurationUse>,
    outputs: PublishedOutputs,
): PublishedValues = PublishedValues(this, formulas, uses, outputs)
