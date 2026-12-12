package com.typewritermc.realm.testing

import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.imprint.ImprintManifest
import com.typewritermc.loader.api.HostedArtifact
import com.typewritermc.realm.realmProviderArtifacts

/**
 * The generated provider artifacts a Realm loads from the physical [artifacts] of its deployment, chosen as the Realm
 * itself chooses them, for a test that loads a deployed Realm's providers outside the Realm host.
 */
fun realmProviderArtifactsOf(artifacts: List<HostedArtifact<ImprintManifest>>): List<GeneratedProviderArtifact> =
    realmProviderArtifacts(artifacts)
