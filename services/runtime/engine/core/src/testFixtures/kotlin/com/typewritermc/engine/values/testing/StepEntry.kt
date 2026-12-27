@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.engine.values.testing

import com.typewritermc.authoring.AppliedNativeArguments
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.TypedPath
import com.typewritermc.authoring.field
import com.typewritermc.authoring.root
import com.typewritermc.authoring.typedPath
import com.typewritermc.engine.events.ActionEntry
import com.typewritermc.engine.events.ActionEntryDefinition
import com.typewritermc.engine.events.EventEntryDefinition
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.TriggerableDefinition
import com.typewritermc.engine.pages.SequencePage
import com.typewritermc.events.InteractionContext
import com.typewritermc.formula.Var
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.types.GeneratedNativeField
import com.typewritermc.types.GeneratedRecordNativeBinding
import com.typewritermc.types.NativeBinding
import com.typewritermc.types.NativeBindingFactory
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.closedUse
import com.typewritermc.types.declared
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.FieldDeclaration
import skirout.editor.v1.type_catalog.FieldOwner
import skirout.editor.v1.type_catalog.NamedTypeTemplate
import skirout.editor.v1.type_catalog.NativeBindingId
import skirout.editor.v1.type_catalog.RecordForm
import skirout.editor.v1.type_catalog.RepresentationTemplate
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValuePath
import kotlin.reflect.KClass

/** An action a test gives its behaviour, as an extension declares its own: the step of a chain that only a link reaches. */
data class StepEntry(
    override val page: Ref<PageElements.Element, SequencePage>,
    override val name: String,
    override val placement: GraphPlacement,
    override val condition: Var<Boolean, InteractionContext> = Var.Value(true),
    override val triggers: List<Link> = emptyList(),
    override val changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    override val refused: List<Link> = emptyList(),
) : ActionEntry

/** The catalog declaration of [StepEntry]. Each field is declared as the engine's own entries declare theirs. */
object StepEntryDefinition {
    val id: TypeDefinitionId = TypeDefinitionId.declared("e1f0000000000000000000000000a003")

    val definition: TypeDefinition =
        TypeDefinition(
            id = id,
            parameters = emptyList(),
            representation = RepresentationTemplate.createRecord(fields = fields(), form = RecordForm.CONCRETE),
            parents =
                listOf(NamedTypeTemplate(definition = ActionEntryDefinition.id, arguments = emptyList())),
        )

    private fun fields(): List<FieldDeclaration> {
        val event = EventEntryDefinition.declaration.ownFields.associateBy { it.owner.name }
        val condition = TriggerableDefinition.declaration.ownFields.single()
        return listOf("page", "name", "placement", "condition", "triggers", "changes", "refused").map { name ->
            val like = if (name == condition.owner.name) condition.copy(overrides = listOf(condition.owner)) else event.getValue(name)
            like.copy(owner = FieldOwner(definition = id, name = name))
        }
    }
}

object StepEntryFields {
    val condition: TypedPath<StepEntry, Var<Boolean, InteractionContext>> = path("condition")
    val triggers: TypedPath<StepEntry, List<Link>> = path("triggers")
    val refused: TypedPath<StepEntry, List<Link>> = path("refused")

    private fun <V> path(name: String): TypedPath<StepEntry, V> {
        val declared = StepEntryDefinition.definition.ownFields.single { it.owner.name == name }
        return typedPath(StepEntryDefinition.id, ValuePath.root.field(name), checkNotNull(declared.type.closedUse))
    }
}

/** Binds [StepEntry] as codegen binds a resource. */
object StepEntryNativeBindingFactory : NativeBindingFactory {
    override val definition: TypeDefinitionId = StepEntryDefinition.id
    override val provider: NativeBindingId = NativeBindingId(value = "test.step")
    override val nativeClass: KClass<*> = StepEntry::class

    private val reads: Map<String, (StepEntry) -> Any?> =
        mapOf(
            "page" to StepEntry::page,
            "name" to StepEntry::name,
            "placement" to StepEntry::placement,
            "condition" to StepEntry::condition,
            "triggers" to StepEntry::triggers,
            "changes" to StepEntry::changes,
            "refused" to StepEntry::refused,
        )

    override fun readField(
        value: Any,
        key: String,
    ): Any? = reads.getValue(key)(value as StepEntry)

    @Suppress("UNCHECKED_CAST")
    override fun bind(
        actual: CheckedType,
        arguments: AppliedNativeArguments,
    ): NativeBinding<*> =
        GeneratedRecordNativeBinding(
            checked = actual,
            provider = provider,
            signature = "test.step",
            nativeClass = StepEntry::class,
            fields =
                StepEntryDefinition.definition.ownFields.map { field ->
                    val type = checkNotNull(field.type.closedUse)
                    GeneratedNativeField(field.owner.name, { arguments.resolver.bind(type) }, reads.getValue(field.owner.name))
                },
            construct = { fields ->
                StepEntry(
                    page = fields["page"] as Ref<PageElements.Element, SequencePage>,
                    name = fields["name"] as String,
                    placement = fields["placement"] as GraphPlacement,
                    condition = fields["condition"] as Var<Boolean, InteractionContext>,
                    triggers = fields["triggers"] as List<Link>,
                    changes = fields["changes"] as Var<Changes, InteractionContext>,
                    refused = fields["refused"] as List<Link>,
                )
            },
        )
}

/** A link to the entry [to], a way that is possible while [condition] is met. */
fun link(
    to: String,
    condition: Var<Boolean, InteractionContext> = Var.Value(true),
): Link = Link(Ref(ResourceId(to)), condition)

/** Links to the entries [ids], as an entry stores them. */
fun links(ids: List<String>): List<Link> = ids.map(::link)

/**
 * A step named [id] on the page [page], which runs while [condition] is met, makes [changes] and links to [next], or to
 * [refused] when it is refused. [triggers] are its links when they say more than where they lead.
 */
fun stepEntry(
    id: String,
    next: List<String> = emptyList(),
    refused: List<String> = emptyList(),
    condition: Var<Boolean, InteractionContext> = Var.Value(true),
    changes: Var<Changes, InteractionContext> = Var.Value(Changes.NONE),
    page: String = "sequence",
    triggers: List<Link> = links(next),
): PublishedResource =
    PublishedResource(
        id,
        StepEntryDefinition.id.use(),
        StepEntry(Ref(ResourceId(page)), id, GraphPlacement(), condition, triggers, changes, links(refused)),
    )

private val TypeDefinition.ownFields: List<FieldDeclaration>
    get() = (representation as RepresentationTemplate.RecordWrapper).value.fields
