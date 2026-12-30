package com.typewritermc.realm.catalog

import com.typewritermc.discovery.CatalogAssembly
import com.typewritermc.discovery.CatalogAssemblyContext
import com.typewritermc.discovery.CatalogContributions
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.discovery.GeneratedProviderDeployment
import com.typewritermc.discovery.GeneratedProviderLoader
import com.typewritermc.discovery.assemble
import com.typewritermc.presentation.DefaultPresentationRuntime
import com.typewritermc.presentation.PresentationRuntime
import skirout.editor.v1.type_catalog.CatalogGeneration

/** Loads what [artifacts] provide to a Realm. The caller closes the deployment. */
internal fun loadRealmProviders(
    artifacts: List<GeneratedProviderArtifact>,
    facts: DeploymentFacts,
): GeneratedProviderDeployment =
    GeneratedProviderLoader().load(
        artifacts = artifacts,
        facts = facts,
        domain = DiscoveryDomains.Realm,
        runtimeServices = mapOf(PresentationRuntime::class.java to DefaultPresentationRuntime()),
    )

/** The catalog a Realm publishes as [generation]: [contributions] with the capabilities this deployment provides. */
internal fun GeneratedProviderDeployment.assembleCatalog(
    generation: CatalogGeneration,
    contributions: CatalogContributions = providers.contributions,
): CatalogAssembly =
    contributions.assemble(
        CatalogAssemblyContext(
            generation = generation,
            capabilities = providers.capabilities.map { it.provider.definition },
        ),
    )
