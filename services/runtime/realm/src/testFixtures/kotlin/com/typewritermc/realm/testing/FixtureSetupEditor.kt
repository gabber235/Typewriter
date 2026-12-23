package com.typewritermc.realm.testing

import com.typewritermc.authoring.EditContext
import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.edit.AuthoringPlanRejected
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.edit.WorkingViewEditContext
import com.typewritermc.setup.Setup
import com.typewritermc.testkit.CatalogEncoder
import com.typewritermc.testkit.setup.EditRefused
import com.typewritermc.testkit.setup.SetupEdit
import com.typewritermc.testkit.setup.SetupEditor
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId

/**
 * Runs [test] on a fresh provisioned Realm that holds [setup], committed the way an author commits, and passes it the
 * setup's handles. The Realm keeps [RealmFixture.graphRuns] when it [countsRuns].
 */
suspend fun <H> withSetup(
    setup: Setup<H>,
    storage: RealmStorage = RealmStorage.Memory,
    catalog: RealmCatalog = RealmCatalog(),
    countsRuns: Boolean = false,
    test: suspend RealmFixture.(H) -> Unit,
) {
    RealmFixture.core(storage, catalog, countsRuns).use { realm -> realm.test(realm.withSetup(setup)) }
}

/** Edits through the Realm's own edit context and commits through its admission. */
internal class FixtureSetupEditor(
    private val realm: RealmFixture,
) : SetupEditor {
    override suspend fun <T> edit(
        name: String,
        block: suspend SetupEdit.() -> T,
    ): T =
        realm.views.capture().use { lease ->
            try {
                WorkingViewSetupEdit(WorkingViewEditContext(lease.root, name), lease.root).block()
            } catch (rejected: AuthoringPlanRejected) {
                throw EditRefused(rejected.problems)
            }
        }

    override suspend fun commit(
        edit: PreparedEdit,
        submission: SubmissionKey,
    ): CommitPreparedEditResponse = realm.commit(edit, submission)
}

/** The setup's view of an edit: the Realm's edit context plus its catalog and section ids. */
internal class WorkingViewSetupEdit(
    private val context: WorkingViewEditContext,
    private val view: AuthoringView,
) : SetupEdit,
    EditContext by context {
    override fun encoder(
        id: ResourceId,
        types: List<TypeDefinition>,
    ): CatalogEncoder {
        val declaring = id.toSkir()
        val declared = (context.session.resources[declaring] ?: AuthoringRecord.partial()).copy(types = types)
        val catalog =
            context.session.view
                .next(mapOf(declaring to declared))
                .catalog
        return CatalogEncoder(catalog.checked, catalog.nativeBindings)
    }

    override fun sectionId(definition: TypeDefinitionId): ResourceId? =
        view.resources.entries
            .singleOrNull { (_, record) -> record.configuration.definition == definition }
            ?.key
            ?.toResourceId()

    override fun finish(): PreparedEdit = context.finish()
}
