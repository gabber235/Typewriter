@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.edit

import com.typewritermc.authoring.CheckedWriteResult
import com.typewritermc.authoring.DefaultInitializationRuntime
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.RealmRoot
import com.typewritermc.authoring.RealmRootDefinition
import com.typewritermc.authoring.RealmRootFields
import com.typewritermc.authoring.RealmSection
import com.typewritermc.authoring.RealmSectionDefinition
import com.typewritermc.authoring.RealmSections
import com.typewritermc.authoring.boundCollectionPath
import com.typewritermc.authoring.edit.digest
import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.record
import com.typewritermc.game.GameDefinition
import com.typewritermc.game.GameFields
import com.typewritermc.game.GameValue
import com.typewritermc.game.GameValueDefinition
import com.typewritermc.game.GameValues
import com.typewritermc.identity.PrincipalId
import com.typewritermc.library.LibraryDefinition
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.realm.formula.declaresRealmRoot
import com.typewritermc.realm.formula.gameValueTypes
import com.typewritermc.realm.formula.sectionTypes
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.Ref
import com.typewritermc.types.actualType
import com.typewritermc.types.canonicalText
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.items
import com.typewritermc.types.payload
import com.typewritermc.types.toResourceId
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.CommitPreparedEditRequest
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditSubmission
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.util.UUID
import skirout.kernel.v1.principal_id.PrincipalId as SkirPrincipalId

/**
 * Creates what is missing of the realm root, every concrete section type and every concrete value of the game, and has each
 * value of the game say what its extension says now.
 *
 * Runs once on Realm start, after routed authoring is wired and outside catalog admission, so it commits like any
 * other edit and cannot deadlock with a commit. A type added by a new extension is created on the next start.
 * Missing sections are appended to the root, the library first since the panel opens a realm on its first section, and
 * the others in display name order; a fresh realm gets everything in one edit. A realm that has it all is left untouched.
 *
 * [newId] names its edit, which the ids of the links it inserts come from, and each resource it creates; never the same twice.
 */
internal class RealmStructureProvisioning(
    private val authoring: AuthoringRepository,
    private val realmId: String,
    private val newId: () -> String = { UUID.randomUUID().toString() },
) {
    suspend fun ensure(views: AuthoringViewStore) {
        val edit = views.capture().use { lease -> prepare(lease.root) } ?: return
        val submission =
            EditSubmission(
                key = "realm-structure:${UUID.randomUUID()}",
                window = authoring.window,
                initiatedBy = null,
                participants = emptyList(),
                reply = AuthoringScope.ResourcesWrapper(emptyList()),
            )
        val request = CommitPreparedEditRequest(edit = edit, submission = submission).digest()
        val result =
            authoring.commit(edit, EditAttempt.of(SkirPrincipalId(kind = PrincipalId.REALM, id = realmId), submission, request))
        check(result is CommitPreparedEditResponse.CommittedWrapper) { "The realm root and sections could not be created: $result" }
    }

    /**
     * The edit that brings the root, the sections and the values of the game of [view] up to date, or null when they are. A
     * catalog that declares no usable realm root has no structure to provision, and neither has a realm with more than one root.
     */
    internal suspend fun prepare(view: AuthoringView): PreparedEdit? {
        val catalog = view.catalog
        if (!catalog.checked.declaresRealmRoot()) return null
        val present = view.resources.values.mapTo(hashSetOf()) { it.configuration.definition }
        val values =
            catalog.checked
                .gameValueTypes()
                .sortedBy { it.definition.canonicalText }
                .associate { it.definition to declaredRecord(view, it) }
        val missingValues = values.filterKeys { it !in present }.values
        val outdated = view.outdated(values)
        val missing = view.sectionTypes().filter { it.definition !in present }
        val roots = view.resources.filterValues { it.configuration.definition == RealmRootDefinition.id }.keys
        // A realm with two roots has no root to put sections in; its singleton_exists findings ask a creator to keep one.
        if (roots.size > 1) return null
        val existingRoot = roots.singleOrNull()
        if (existingRoot != null && missing.isEmpty() && missingValues.isEmpty() && outdated.isEmpty()) return null
        val edit = WorkingViewEditContext(view, "realm-structure:${newId()}")
        val root = existingRoot ?: newResource().also { edit.create(it.toResourceId(), rootRecord(view)) }
        val links = boundCollectionPath(ValueLocation.of(root, RealmRootFields.sections.path))
        val linkBinding = catalog.binding<Ref<RealmSections.Root, RealmSection>>(sectionLink)
        val created =
            missing.associate { type ->
                val section = newResource()
                edit.create(section.toResourceId(), defaultRecord(view, type))
                edit.insert(links, edit.lastItem(root, RealmRootFields.sections.path), linkBinding.encode(Ref(section.toResourceId())))
                type.definition to section
            }
        if (missingValues.isNotEmpty()) {
            val existingGame = view.resources.filterValues { it.configuration.definition == GameDefinition.id }.keys
            val game = created[GameDefinition.id] ?: existingGame.first()
            edit.addValues(view, game, missingValues)
        }
        outdated.forEach { (at, value) ->
            check(edit.checkedSet(at, value) == CheckedWriteResult.Applied) { "What the game has at $at could not be brought up to date." }
        }
        return edit.finish()
    }

    /** Every concrete section type in the order the sections of a new realm have. */
    private fun AuthoringView.sectionTypes(): List<NamedTypeUse> {
        val displayName = { type: NamedTypeUse ->
            catalog.displays
                .publishedType(type.definition)
                ?.display
                ?.name
        }
        return catalog.checked.sectionTypes().sortedWith(
            compareByDescending<NamedTypeUse> { it.definition == LibraryDefinition.id }
                .thenBy(displayName)
                .thenBy { it.definition.canonicalText },
        )
    }

    /** Each field of a value of the game that is not what its type in [declared] says now, with what that says. */
    private fun AuthoringView.outdated(declared: Map<TypeDefinitionId, AuthoringRecord>): List<Pair<ValueLocation, DataValue>> =
        resources.flatMap { (id, stored) ->
            val fields = declared[stored.configuration.definition]?.fields.orEmpty()
            fields.filter { stored.field(it.name) != it.value }.map { ValueLocation.of(id).field(it.name) to it.value }
        }

    private suspend fun WorkingViewEditContext.addValues(
        view: AuthoringView,
        game: ResourceId,
        records: Collection<AuthoringRecord>,
    ) {
        val links = boundCollectionPath(ValueLocation.of(game, GameFields.values.path))
        val linkBinding = view.catalog.binding<Ref<GameValues.Game, GameValue>>(valueLink)
        records.forEach { record ->
            val value = newResource()
            create(value.toResourceId(), record)
            insert(links, lastItem(game, GameFields.values.path), linkBinding.encode(Ref(value.toResourceId())))
        }
    }

    private fun rootRecord(view: AuthoringView): AuthoringRecord =
        view.catalog.binding<RealmRoot>(RealmRootDefinition.id.use()).recordOf(RealmRoot())

    /** What the Kotlin class of [type] says of itself, which gives every field a default. */
    private fun declaredRecord(
        view: AuthoringView,
        type: NamedTypeUse,
    ): AuthoringRecord {
        val binding = view.catalog.binding<Any>(type.use)
        val kind = checkNotNull(binding.nativeClass) { "$type has no Kotlin class." }.java
        val create = kind.declaredConstructors.firstOrNull { it.parameterCount == 0 }
        return binding.recordOf(checkNotNull(create) { "Every field of ${kind.name} needs a default." }.newInstance())
    }

    private fun <T> NativeBinding<T>.recordOf(value: T): AuthoringRecord {
        val encoded = encode(value) as DataValue.NamedWrapper
        return AuthoringRecord.of(
            TypeSelection.of(encoded.actualType),
            (encoded.payload as DataValue.RecordWrapper).value,
        )
    }

    private suspend fun defaultRecord(
        view: AuthoringView,
        type: NamedTypeUse,
    ): AuthoringRecord {
        val catalog = view.catalog
        val prepared =
            DefaultInitializationRuntime(catalog.checked, catalog.nativeBindings).prepare(
                ValuePreparationRequest(
                    catalog = catalog.generation,
                    target = PreparationTarget.RecordWrapper(TypeSelection.of(type)),
                    suppliedValue = null,
                ),
            )
        val content = prepared.content
        check(content is PreparedContent.RecordWrapper) { "The type $type must be creatable as a record without input." }
        return content.record
    }

    private fun WorkingViewEditContext.lastItem(
        resource: ResourceId,
        list: ValuePath,
    ): ItemId? =
        (
            session.resources
                .getValue(resource)
                .valueAt(list)
                ?.unwrapNamed() as? DataValue.ListValueWrapper
        )?.items
            ?.lastOrNull()
            ?.id

    private fun newResource() = ResourceId(value = newId())

    private companion object {
        val sectionLink =
            RealmSections.Root.Definition.id
                .use(listOf(RealmSectionDefinition.id.use()))
        val valueLink =
            GameValues.Game.Definition.id
                .use(listOf(GameValueDefinition.id.use()))
    }
}

private fun CheckedCatalog.readyOrNull(use: TypeUse): CheckedType? = (resolve(use) as? Resolution.Ready)?.value

private fun CheckedCatalog.ready(use: TypeUse): CheckedType = requireNotNull(readyOrNull(use)) { "The catalog has no usable $use." }

@Suppress("UNCHECKED_CAST")
private fun <T> AuthoringCatalogLease.binding(use: TypeUse): NativeBinding<T> = nativeBindings.bind(checked.ready(use)) as NativeBinding<T>
