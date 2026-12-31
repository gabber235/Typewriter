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
import com.typewritermc.realm.testing.serve
import com.typewritermc.setup.Setup
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.catalog.EditorCatalog
import skirout.editor.v1.catalog.PreparationDraft
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.publication.PublicationStatus
import skirout.editor.v1.publication.PublicationView
import skirout.editor.v1.publication.PublicationViewId
import java.nio.file.Path
import java.util.UUID

/** Saved content and the catalog that types it, as the panel receives them. */
class SavedContent(
    val catalog: EditorCatalog,
    val state: AuthoringState,
)

/** What a Realm holding the example content tells the panel. */
class ExampleRealm(
    val saved: SavedContent,
    val starts: List<PreparationDraft>,
    val answers: PanelAnswers,
)

/**
 * What a Realm on the packed [artifacts] publishes. Reading them takes longer than all the rest, so several Realms on the
 * same ones are best started from one.
 */
fun exampleCatalog(artifacts: List<Path>): RealmCatalog = RealmCatalog(realm = realmProviderArtifactsOf(hosted(artifacts)))

/**
 * Starts a Realm on [catalog], writes the [content] into it as an author does, and reads what the
 * panel receives. Fails when the Realm refuses the content or finds an error in it, so an example never shows content
 * the definitions no longer allow.
 */
suspend fun exampleRealm(
    catalog: RealmCatalog,
    content: Setup<*> = exampleContent,
): ExampleRealm = written(catalog, content) { ExampleRealm(soundContent(content), panelStarts(), panelAnswers()) }

/** What the panel receives of [content] once a Realm on [catalog] saved it, refused as in [exampleRealm]. */
suspend fun savedContent(
    catalog: RealmCatalog,
    content: Setup<*>,
): SavedContent = written(catalog, content) { soundContent(content) }

/** What the panel receives of one of every value, see [writeEveryValue]. A value nobody filled in yet may be a problem. */
suspend fun everyValue(catalog: RealmCatalog): SavedContent =
    started("values", catalog) {
        writeEveryValue()
        SavedContent(panelCatalog(), exampleState())
    }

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
    catalog: RealmCatalog,
    content: Setup<*> = troubledContent,
): TroubledRealm =
    written(catalog, content) {
        TroubledRealm(exampleState(), panelReview().copy(id = PublicationViewId(value = "example:review"))).also {
            check(it.review.status is PublicationStatus.BlockedWrapper) { "Nothing blocks the troubled content: ${it.review.status}" }
        }
    }

private suspend fun <T> written(
    catalog: RealmCatalog,
    content: Setup<*>,
    read: suspend RealmFixture.() -> T,
): T =
    started(content.name.value, catalog) {
        withSetup(content)
        read()
    }

/**
 * The saved state, under a name that is the same each time: the Realm names every view of its content anew, and nothing in
 * the content refers to that name.
 */
private suspend fun RealmFixture.exampleState(): AuthoringState =
    panelState().copy(confirmedObservation = AuthoringObservationId(value = "example:saved"))

/**
 * Names what the Realm of the content called [name] provisions the same in every run, where a deployed Realm takes random
 * ids. Realms with other content get other ids, since the panel shows several of them together.
 */
private fun exampleIds(name: String): () -> String {
    var made = 0
    return { UUID.nameUUIDFromBytes("example-realm:$name:${made++}".toByteArray()).toString() }
}

/** A Realm without game servers: one that waits for their reports refuses every item and effect until they come in. */
private suspend fun <T> started(
    name: String,
    catalog: RealmCatalog,
    work: suspend RealmFixture.() -> T,
): T =
    RealmFixture.core(catalog = catalog, newId = exampleIds(name)).use {
        it.serve()
        it.work()
    }

private suspend fun RealmFixture.soundContent(content: Setup<*>): SavedContent {
    val state = exampleState()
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
    return SavedContent(panelCatalog(), state)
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
