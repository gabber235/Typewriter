package com.typewritermc.realm.testing

import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.loader.api.HostedArtifactPackage
import com.typewritermc.realm.realmProviderArtifacts

/**
 * The generated provider artifacts a Realm loads from the [artifacts] its host staged for it, chosen as the Realm itself
 * chooses them, for a test that loads a deployed Realm's providers outside the Realm host.
 */
fun realmProviderArtifactsOf(artifacts: HostedArtifactPackage): List<GeneratedProviderArtifact> = artifacts.realmProviderArtifacts()
