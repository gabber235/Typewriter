@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.testkit.setup

import com.typewritermc.authoring.CheckedWriteResult
import com.typewritermc.authoring.EditContext
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.boundCollectionPath
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.authoring.text
import com.typewritermc.authoring.with
import com.typewritermc.formula.Fields
import com.typewritermc.setup.Setup
import com.typewritermc.setup.SetupName
import com.typewritermc.setup.SetupOwner
import com.typewritermc.setup.SetupPart
import com.typewritermc.testkit.CatalogEncoder
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import java.util.UUID

/** The realm operations a setup needs; in process for Realm tests, over NATS for a running Realm. */
interface SetupEditor {
    /**
     * Runs [block] in a fresh edit context over the current authored state and catalog. A realm that checks each write
     * as it is made throws [EditRefused] for a write it refuses.
     */
    suspend fun <T> edit(
        name: String,
        block: suspend SetupEdit.() -> T,
    ): T

    /** Commits [edit] as the save attempt [submission] through the commit route as a member. */
    suspend fun commit(
        edit: PreparedEdit,
        submission: SubmissionKey,
    ): CommitPreparedEditResponse
}

/** An [EditContext] plus what a setup must read: the encoder of its records and the realm's section ids. */
interface SetupEdit : EditContext {
    /**
     * The encoder over what this edit has staged so far, with [record] as [id] is stored so far, so a part's values can
     * name the types it and earlier parts declare, and those that follow from what it says.
     */
    fun encoder(
        id: ResourceId,
        record: AuthoringRecord,
    ): CatalogEncoder

    /** The realm's single instance of the section type [definition], or null when the realm has none. */
    fun sectionId(definition: TypeDefinitionId): ResourceId?

    /** The prepared edit, with the expectations admission requires. */
    fun finish(): PreparedEdit
}

/** The realm refused a write while the edit was being written, for [problems]. */
class EditRefused(
    val problems: List<ValueProblem>,
) : IllegalStateException(problems.joinToString { "${it.location.resource.value} ${it.location.path.text}: ${it.code}" })

/** The realm refused a setup; [problems] name setup paths, for example `library / books greeting / title: code`. */
class SetupRejected(
    val setup: SetupName,
    val problems: List<String>,
    cause: Throwable? = null,
) : IllegalStateException("Setup ${setup.value} was rejected:\n${problems.joinToString("\n") { "  $it" }}", cause)

/**
 * Applies setups the way an author creates content: each part is created with its owner link unfilled, then a link to
 * it is inserted into its owner's list, which writes both sides. Every part goes into one edit and one commit.
 */
class SetupApplier(
    private val editor: SetupEditor,
) {
    suspend fun apply(setup: Setup<*>) =
        commit(setup, "setup") {
            // Keeps the siblings of one owner list in builder order.
            val lastItem = mutableMapOf<Pair<ResourceId, ValuePath>, ItemId>()
            // A link can only be written once what it leads to is there, so a field with one to a later part waits.
            val later = setup.parts.mapTo(hashSetOf()) { it.id.toSkir() }
            val waiting = mutableListOf<Pair<ValueLocation, DataValue>>()
            for (part in setup.parts) {
                val owner = ownerOf(part)
                val record = record(part)
                val early = record.fields.filter { field -> field.value.leadsToAny(later) }
                create(part.id, early.fold(record) { into, field -> into.with(field.name, DataValue.UNFILLED) })
                early.mapTo(waiting) { ValueLocation.of(part.id, ValuePath.root.field(it.name)) to it.value }
                later -= part.id.toSkir()
                val slot = owner to part.list
                lastItem[slot] = insert(boundCollectionPath(ValueLocation.of(owner, part.list)), lastItem[slot], ownerLink(part))
            }
            for ((at, value) in waiting) {
                val result = checkedSet(at, value)
                if (result is CheckedWriteResult.Rejected) throw EditRefused(result.problems)
            }
        }

    /**
     * Changes what [from] created into what [to] describes, the way an author edits, in one edit and one commit: each
     * part [to] drops is deleted with the parts it owns, on each part both keep every field whose value differs is
     * written, and each part [to] adds is created and linked into its owner's list after the siblings [to] puts before
     * it.
     */
    suspend fun change(
        from: Setup<*>,
        to: Setup<*>,
    ) {
        val before = from.parts.associateBy { it.id }
        val after = to.parts.mapTo(hashSetOf()) { it.id }
        commit(to, "change") {
            // Deleting a part deletes the parts it owns, so only the topmost dropped parts are deleted.
            from.parts
                .filter { it.id !in after }
                .filterNot { part -> (part.owner as? SetupOwner.Part)?.id?.let { it in before && it !in after } == true }
                .forEach { delete(it.id) }
            to.parts.forEachIndexed { index, part ->
                val was = before[part.id]
                if (was == null) {
                    val owner = ownerOf(part)
                    create(part.id, record(part))
                    val siblings = to.parts.take(index).count { ownerOf(it) == owner && it.list == part.list }
                    val list = boundCollectionPath(ValueLocation.of(owner, part.list))
                    insert(list, members(list).getOrNull(siblings - 1), ownerLink(part))
                } else {
                    val written = record(was).fields.associateBy { it.name }
                    record(part).fields.filter { it != written[it.name] }.forEach { field ->
                        val result = checkedSet(ValueLocation.of(part.id, ValuePath.root.field(field.name)), field.value)
                        if (result is CheckedWriteResult.Rejected) throw EditRefused(result.problems)
                    }
                }
            }
        }
    }

    /**
     * Deletes what [setup] created, the way an author deletes content, in one edit and one commit: each part a section
     * owns is deleted, and the realm deletes the parts those own with them.
     */
    suspend fun remove(setup: Setup<*>) =
        commit(setup, "remove") {
            setup.parts.filter { it.owner is SetupOwner.Section }.forEach { delete(it.id) }
        }

    /** Writes [write] for [setup] in one edit and commits it as one save attempt of [kind]. */
    private suspend fun commit(
        setup: Setup<*>,
        kind: String,
        write: suspend SetupEdit.() -> Unit,
    ) {
        val edit =
            try {
                editor.edit("$kind:${setup.name.value}") {
                    write()
                    finish()
                }
            } catch (refused: EditRefused) {
                throw SetupRejected(setup.name, setup.describe(refused.problems), refused)
            }
        val response = editor.commit(edit, SubmissionKey("$kind:${UUID.randomUUID()}"))
        if (response !is CommitPreparedEditResponse.CommittedWrapper) throw SetupRejected(setup.name, setup.describe(response))
    }
}

/** The resource whose list holds [part]: the part that owns it, or the realm's section of its kind. */
private fun SetupEdit.ownerOf(part: SetupPart): ResourceId =
    when (val owner = part.owner) {
        is SetupOwner.Part -> {
            owner.id
        }

        is SetupOwner.Section -> {
            sectionId(owner.definition) ?: error("The realm has no ${owner.type.simpleName}; is its extension loaded?")
        }
    }

/** Whether a link anywhere in this value leads to one of [resources]. */
private fun DataValue.leadsToAny(resources: Set<skirout.kernel.v1.resource_id.ResourceId>): Boolean =
    when (this) {
        is DataValue.LinkWrapper -> value.target.resource in resources || value.target.inlet in resources
        is DataValue.NamedWrapper -> value.payload.leadsToAny(resources)
        is DataValue.RecordWrapper -> value.fields.any { it.value.leadsToAny(resources) }
        is DataValue.ListValueWrapper -> value.items.any { it.value.leadsToAny(resources) }
        is DataValue.SetValueWrapper -> value.items.any { it.value.leadsToAny(resources) }
        is DataValue.MapValueWrapper -> value.rows.any { it.key.leadsToAny(resources) || it.value.leadsToAny(resources) }
        else -> false
    }

/** The record an author's create would carry for [part], with its owner link left for the insert to fill. */
private fun SetupEdit.record(part: SetupPart): AuthoringRecord {
    val held = part.assigned.mapNotNull { (name, value) -> (value as? SetupStored)?.let { name to it } }.toMap()
    val inputs = part.assigned.mapNotNull { (name, value) -> (value as? SetupInputs)?.let { name to it } }.toMap()
    val staged =
        held.entries
            .fold(declaring(part)) { into, (name, content) ->
                into.with(name, content.stored(part.id, encoder(part.id, declaring(part))::encode))
            }.let { declared ->
                inputs.entries.fold(declared) { into, (name, value) -> into.with(name, encoder(part.id, declaring(part)).encode(value)) }
            }
    // What such a part holds decides its last type argument, so only its content knows that one.
    val arguments =
        if (held.isEmpty()) part.arguments else part.arguments.dropLast(1) + TypeDefinitionId.derived(part.id.toSkir(), "T").use()
    val plain =
        part.copy(
            assigned =
                part.assigned + held.mapValues { (name, content) -> content.placeholder(checkNotNull(staged.field(name))) },
        )
    val written = encoder(part.id, staged).record(part.definition.use(arguments), plain.construct()).copy(types = part.types)
    val record = (held.keys + inputs.keys).fold(written) { into, name -> into.with(name, checkNotNull(staged.field(name))) }
    return part.ownerField?.let { record.with(it.serialized, DataValue.UNFILLED) } ?: record
}

/** [part] before any of its fields are written. */
private fun declaring(part: SetupPart): AuthoringRecord =
    AuthoringRecord.partial(configuration = TypeSelection.of(part.definition), types = part.types)

/** The owner list item for [part], pointing back at the part's owner field when it has one. */
private fun SetupEdit.ownerLink(part: SetupPart): DataValue =
    encoder(part.id, declaring(part))
        .encode(part.item, Ref<Nothing, Nothing>(part.id, part.ownerField?.let { ValuePath.root.field(it.serialized) }))

/** Rejection problems as setup paths; other responses as they are. */
private fun Setup<*>.describe(response: CommitPreparedEditResponse): List<String> =
    when (response) {
        is CommitPreparedEditResponse.RejectedErrorWrapper -> {
            describe(response.value)
        }

        else -> {
            listOf(response.toString())
        }
    }

private fun Setup<*>.describe(problems: List<ValueProblem>): List<String> =
    problems.map { problem -> "${pathOf(problem.location.resource.toResourceId())} ${problem.location.path.text}: ${problem.code}" }
