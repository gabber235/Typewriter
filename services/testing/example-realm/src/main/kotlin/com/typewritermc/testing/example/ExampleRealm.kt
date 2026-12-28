package com.typewritermc.testing.example

import com.typewritermc.imprint.EngineManifest
import com.typewritermc.imprint.ExtensionManifest
import com.typewritermc.imprint.RealmManifest
import com.typewritermc.imprint.archive.ImprintArchive
import com.typewritermc.loader.api.HostedArtifact
import com.typewritermc.loader.api.HostedArtifactPackage
import com.typewritermc.loader.api.HostedExtensionArtifact
import com.typewritermc.realm.testing.PanelAnswers
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.panelAnswers
import com.typewritermc.realm.testing.panelCatalog
import com.typewritermc.realm.testing.panelReview
import com.typewritermc.realm.testing.panelStarts
import com.typewritermc.realm.testing.panelState
import com.typewritermc.realm.testing.realmProviderArtifactsOf
import com.typewritermc.setup.Setup
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.catalog.EditorCatalog
import skirout.editor.v1.catalog.PreparationDraft
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.publication.PublicationStatus
import skirout.editor.v1.publication.PublicationView
import java.nio.file.Path

/** What a Realm holding the example content tells the panel. */
class ExampleRealm(
    val catalog: EditorCatalog,
    val state: AuthoringState,
    val starts: List<PreparationDraft>,
    val answers: PanelAnswers,
)

/**
 * Starts a Realm on the packed [artifacts], writes the [content] into it as an author does, and reads what the
 * panel receives. Fails when the Realm refuses the content or finds an error in it, so an example never shows content
 * the definitions no longer allow.
 */
suspend fun exampleRealm(
    artifacts: List<Path>,
    content: Setup<*> = exampleContent,
): ExampleRealm = written(artifacts, content) { ExampleRealm(panelCatalog(), soundState(content), panelStarts(), panelAnswers()) }

/** What the panel receives of [content] once a Realm on the packed [artifacts] saved it, refused as in [exampleRealm]. */
suspend fun exampleState(
    artifacts: List<Path>,
    content: Setup<*>,
): AuthoringState = written(artifacts, content) { soundState(content) }

/** Saved content that cannot be published, and the review in which the Realm says why. */
class TroubledRealm(
    val state: AuthoringState,
    val review: PublicationView,
)

/**
 * What the panel receives of [content] with problems on purpose, written as in [exampleRealm]. Fails when nothing keeps
 * the content from being published, so the example never loses its problems unseen.
 */
suspend fun troubledRealm(
    artifacts: List<Path>,
    content: Setup<*> = troubledContent,
): TroubledRealm =
    written(artifacts, content) {
        TroubledRealm(panelState(), panelReview()).also {
            check(it.review.status is PublicationStatus.BlockedWrapper) { "Nothing blocks the troubled content: ${it.review.status}" }
        }
    }

private suspend fun <T> written(
    artifacts: List<Path>,
    content: Setup<*>,
    read: suspend RealmFixture.() -> T,
): T =
    RealmFixture.core(catalog = RealmCatalog(realm = realmProviderArtifactsOf(hosted(artifacts)))).use { realm ->
        realm.withSetup(content)
        realm.read()
    }

private suspend fun RealmFixture.soundState(content: Setup<*>): AuthoringState {
    val state = panelState()
    val errors = state.findings.flatMap { it.findings }.filter { it.severity == DiagnosticSeverity.ERROR }
    check(errors.isEmpty()) {
        errors.joinToString("\n", prefix = "The example content has problems:\n") { problem ->
            val resource = problem.primary?.resource?.value
            val place =
                content.parts
                    .firstOrNull { it.id.value == resource }
                    ?.path
                    ?.joinToString(" / ") ?: resource
            "  $place: ${problem.code}: ${problem.message}"
        }
    }
    return state
}

private fun hosted(artifacts: List<Path>): HostedArtifactPackage {
    val manifests = artifacts.associateWith(ImprintArchive::require)
    return HostedArtifactPackage(
        runtimeArtifact = manifests.firstNotNullOf { (path, manifest) -> (manifest as? RealmManifest)?.let { HostedArtifact(path, it) } },
        extensions =
            manifests.mapNotNull { (path, manifest) ->
                (manifest as? ExtensionManifest)?.let { HostedExtensionArtifact(it.id, path, it, sourceParts = emptyList()) }
            },
        catalogArtifacts = manifests.mapNotNull { (path, manifest) -> (manifest as? EngineManifest)?.let { HostedArtifact(path, it) } },
    )
}
