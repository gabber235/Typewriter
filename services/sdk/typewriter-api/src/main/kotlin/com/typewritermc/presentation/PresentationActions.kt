package com.typewritermc.presentation

import com.typewritermc.authoring.TypedPath
import com.typewritermc.dsl.TypewriterDsl
import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.MayBeMissing
import com.typewritermc.expression.and
import com.typewritermc.expression.call
import com.typewritermc.expression.conditional
import com.typewritermc.expression.eq
import com.typewritermc.expression.field
import com.typewritermc.expression.literal
import com.typewritermc.expression.operations.PortableOperationCatalog
import com.typewritermc.expression.orElse
import com.typewritermc.expression.shortcuts.countOf
import com.typewritermc.expression.shortcuts.endsWith
import com.typewritermc.expression.shortcuts.isNotNull
import com.typewritermc.expression.shortcuts.lift
import com.typewritermc.expression.shortcuts.removePrefix
import com.typewritermc.expression.shortcuts.removeSuffix
import com.typewritermc.expression.shortcuts.startsWith
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.VarComputedDefinition
import com.typewritermc.formula.VarValueDefinition
import com.typewritermc.types.ResourceId
import com.typewritermc.types.ResourceIdDefinition
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.template
import com.typewritermc.types.use
import skirout.editor.v1.action.EditorAction
import skirout.editor.v1.action.LocalEditorAction
import skirout.editor.v1.action.ResourceNavigationMode
import skirout.editor.v1.binding.BindingRef
import skirout.editor.v1.presentation.PresentationNode
import skirout.editor.v1.type_catalog.CapabilityId
import skirout.editor.v1.type_catalog.ExpressionBindingId
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.ValuePath

/** Owns completion for one configured scope before its parent captures child nodes. */
internal class ControlScopeSession<S>(
    val receiver: S,
    private val finish: (MutableList<PresentationNode>) -> Unit,
) {
    private var finished = false

    fun finishInto(target: MutableList<PresentationNode>) {
        check(!finished) { "The scoped configuration has already finished." }
        finish(target)
        finished = true
    }
}

open class PresentationInput<Value, Scope> internal constructor(
    val binding: BindingRef,
    internal val session: ControlScopeSession<Scope>,
    internal val expected: TypeTemplate? = null,
    internal val rebind: ((BindingRef, MutableList<PresentationNode>) -> ControlScopeSession<Scope>)? = null,
) {
    val scope: Scope get() = session.receiver
}

/** Reads the value this input binds, which may be missing. */
internal fun <Value> PresentationInput<Value, *>.read(): Expr<Value, com.typewritermc.expression.MayBeMissing> =
    com.typewritermc.expression.inputExpression(binding.bindingId, binding.path)

class EditablePresentationInput<Value, Scope> internal constructor(
    binding: BindingRef,
    session: ControlScopeSession<Scope>,
) : PresentationInput<Value, Scope>(binding, session)

data class PresentationParameter<Value>(
    val binding: ExpressionBindingId,
)

fun <Value> presentationParameter(name: String): PresentationParameter<Value> {
    require(name.isNotBlank()) { "Presentation parameter names must not be blank." }
    require(!name.startsWith("context:")) { "Presentation parameters cannot shadow caller inputs." }
    return PresentationParameter(ExpressionBindingId(value = name))
}

/**
 * An editor action an interaction runs. Its expressions are lowered and checked against the slot types of the action
 * when the interaction holding it is built, so an action cannot carry an ill typed value into the wire.
 */
class PresentationAction private constructor(
    internal val consequence: Consequence?,
    internal val lower: (PresentationBuildState) -> EditorAction,
) {
    internal constructor(lower: (PresentationBuildState) -> EditorAction) : this(null, lower)

    /** This action, telling [consequence] wherever it can be pressed. */
    infix fun withConsequence(consequence: Consequence): PresentationAction {
        require(this.consequence == null) { "An action has one consequence." }
        return PresentationAction(consequence, lower)
    }
}

/** The caller supplied values actions may read: the resource acted for and the selected resources. */
object ActionContext {
    /** The resource the action acts for. */
    val subject: Expr<ResourceId, Handled> = com.typewritermc.expression.inputExpression(ACTION_SUBJECT)

    /** The resources selected where the action runs. */
    val selection: Expr<List<ResourceId>, Handled> = com.typewritermc.expression.inputExpression(ACTION_SELECTION)
}

/** An authoring capability with the type of its initial input, so the input an action passes is checked. */
interface AuthoringCapability<Input> {
    val id: CapabilityId

    /** The type of the initial input; a capability without input declares the unit type. */
    val input: TypeTemplate
}

/** Opens, reveals or edits the resource [resource] evaluates to, which may read [ActionContext]. */
fun navigate(
    resource: Expr<ResourceId, Handled>,
    mode: ResourceNavigationMode = ResourceNavigationMode.OPEN,
): PresentationAction =
    PresentationAction { state ->
        state.actionContext()
        EditorAction.createNavigate(resource = state.lower(resource, ResourceIdDefinition.id.template()), mode = mode)
    }

/** Enters authoring preparation of [capability] for [targets], the selection by default, starting from [input]. */
fun <Input> authoring(
    capability: AuthoringCapability<Input>,
    input: Expr<Input, Handled>,
    targets: Expr<List<ResourceId>, Handled> = ActionContext.selection,
): PresentationAction = authoringAction(capability, input, targets)

/** Enters authoring preparation of [capability], which takes no input, for [targets], the selection by default. */
fun authoring(
    capability: AuthoringCapability<Unit>,
    targets: Expr<List<ResourceId>, Handled> = ActionContext.selection,
): PresentationAction = authoringAction(capability, null, targets)

private fun authoringAction(
    capability: AuthoringCapability<*>,
    input: Expr<*, Handled>?,
    targets: Expr<List<ResourceId>, Handled>,
): PresentationAction =
    PresentationAction { state ->
        state.actionContext()
        state.capability(capability.id)
        EditorAction.createAuthoring(
            capability = capability.id,
            targets = state.lower(targets, StandardTypes.list.template(listOf(ResourceIdDefinition.id.template()))),
            initialInput = input?.let { state.lower(it, capability.input) },
        )
    }

/** Replaces the value of this input with [value]. */
fun <V> EditablePresentationInput<V, *>.set(value: Expr<V, Handled>): PresentationAction =
    PresentationAction { state ->
        EditorAction.LocalWrapper(
            LocalEditorAction.createSetValue(target = binding, value = state.lower(value, state.typeOf(binding))),
        )
    }

/**
 * Replaces the value of this input with [value], read once at the click, as an edit of the value saved at that moment.
 * The interaction is unavailable while [value] is missing, such as the name of a player nobody chose yet.
 */
fun <V> PresentationInput<V, *>.capture(value: Expr<V, MayBeMissing>): PresentationAction = capture(binding, value, null)

private fun capture(
    target: BindingRef,
    value: Expr<*, MayBeMissing>,
    expected: TypeTemplate?,
): PresentationAction =
    PresentationAction { state ->
        EditorAction.LocalWrapper(
            LocalEditorAction.createSetValue(
                target = target,
                value = state.lower(value, expected ?: state.typeOf(target), mayBeMissing = true),
            ),
        )
    }

/** The plain case of a variable. Use [isPlain] to show actions only while the author is editing that case. */
class PlainValue<V> internal constructor(
    private val target: BindingRef,
    private val type: TypeTemplate,
    plain: Expr<Var.Value<V, *>?, MayBeMissing>,
) {
    val isPlain = plain.isNotNull().orElse(literal(false))
    val value: Expr<V, MayBeMissing> = plain.field("value")

    /** Edits only the plain field. It cannot replace a formula with a literal. */
    fun capture(value: Expr<V, MayBeMissing>): PresentationAction = capture(target.field("value"), value, type)
}

/** Read the field on Var.Value, since a computed variable has only a formula. */
fun <V, C> PresentationInput<Var<V, C>, *>.plainValue(): PlainValue<V> {
    val arguments = requireNotNull(expected as? TypeTemplate.NamedWrapper).value.arguments
    val plain = VarValueDefinition.id.template(arguments)
    return PlainValue(binding, arguments.first(), call(PortableOperationCatalog.VALUE_CAST, read(), typeArguments = listOf(plain)))
}

/**
 * What a creator wrote here: the plain value as [text] tells it, or the source of the formula that computes it. A formula
 * that is only a text counts as that text.
 */
fun <V, C> PresentationInput<Var<V, C>, *>.written(
    text: (Expr<V, MayBeMissing>) -> Expr<String, MayBeMissing>,
): Expr<String, MayBeMissing> {
    val plain = plainValue()
    return conditional(plain.isPlain, then = text(plain.value), otherwise = formulaSource())
}

/** The source of the formula that computes this variable, which is missing for a plain value. */
fun <V, C> PresentationInput<Var<V, C>, *>.formulaSource(): Expr<String, MayBeMissing> {
    val arguments = requireNotNull(expected as? TypeTemplate.NamedWrapper).value.arguments
    val computed =
        call<Var.Computed<V, C>?, MayBeMissing>(
            PortableOperationCatalog.VALUE_CAST,
            read(),
            typeArguments = listOf(VarComputedDefinition.id.template(arguments)),
        )
    return computed.field<Formula>("formula").field<String>("source").withoutQuotes()
}

private fun Expr<String, MayBeMissing>.withoutQuotes(): Expr<String, MayBeMissing> {
    val onlyText = startsWith("\"").and(endsWith("\"")).and(countOf("\"") eq literal(2).lift())
    return conditional(onlyText, then = removePrefix("\"").removeSuffix("\""), otherwise = this)
}

/** Inserts [value] after the item [item] of this list, or first when [item] is null. */
fun <Item> EditablePresentationInput<List<Item>, *>.insertAfter(
    item: ItemId?,
    value: Expr<Item, Handled>,
): PresentationAction =
    PresentationAction { state ->
        EditorAction.LocalWrapper(
            LocalEditorAction.createInsertListItem(target = binding, after = item, value = state.lower(value, state.itemOf(binding))),
        )
    }

/** Appends [value] to this list. */
fun <Item> EditablePresentationInput<List<Item>, *>.append(value: Expr<Item, Handled>): PresentationAction =
    PresentationAction { state ->
        EditorAction.LocalWrapper(
            LocalEditorAction.createAppendListItem(target = binding, value = state.lower(value, state.itemOf(binding))),
        )
    }

fun EditablePresentationInput<*, *>.removeItem(item: ItemId): PresentationAction =
    local { LocalEditorAction.createRemoveListItem(target = binding, item = item) }

fun EditablePresentationInput<*, *>.duplicateItem(item: ItemId): PresentationAction =
    local { LocalEditorAction.createDuplicateListItem(target = binding, item = item) }

fun EditablePresentationInput<*, *>.moveItem(
    item: ItemId,
    after: ItemId?,
): PresentationAction = local { LocalEditorAction.createMoveListItem(target = binding, item = item, after = after) }

/** Inserts a row of [key] and [value] into this map. */
fun <K, V> EditablePresentationInput<Map<K, V>, *>.insertRow(
    key: Expr<K, Handled>,
    value: Expr<V, Handled>,
): PresentationAction =
    PresentationAction { state ->
        val map = state.type.rebind(state.typeOf(binding))
        EditorAction.LocalWrapper(
            LocalEditorAction.createInsertMapRow(
                target = binding,
                key = state.lower(key, map.nested(NestedPresentationSlot.Keys).type.type),
                value = state.lower(value, map.nested(NestedPresentationSlot.Values).type.type),
            ),
        )
    }

/** Replaces the key and value of the row [row] of this map. */
fun <K, V> EditablePresentationInput<Map<K, V>, *>.updateRow(
    row: ItemId,
    key: Expr<K, Handled>,
    value: Expr<V, Handled>,
): PresentationAction =
    PresentationAction { state ->
        val map = state.type.rebind(state.typeOf(binding))
        EditorAction.LocalWrapper(
            LocalEditorAction.createUpdateMapRow(
                target = binding,
                row = row,
                key = state.lower(key, map.nested(NestedPresentationSlot.Keys).type.type),
                value = state.lower(value, map.nested(NestedPresentationSlot.Values).type.type),
            ),
        )
    }

fun EditablePresentationInput<*, *>.removeRow(row: ItemId): PresentationAction =
    local { LocalEditorAction.createRemoveMapRow(target = binding, row = row) }

fun <V> EditablePresentationInput<V, *>.chooseForm(type: AppliedPresentation<out V>): PresentationAction =
    local { LocalEditorAction.createChooseForm(target = binding, type = type.type.use) }

private fun local(action: () -> LocalEditorAction): PresentationAction = PresentationAction { EditorAction.LocalWrapper(action()) }

private fun PresentationBuildState.itemOf(binding: BindingRef): TypeTemplate =
    requireNotNull(itemType(typeOf(binding))) { "List actions target a list." }

/** Preset fields of a resource that a create action makes. */
@TypewriterDsl
class CreateResourceScope internal constructor() {
    internal val fields = linkedMapOf<ValuePath, Expr<*, *>>()

    /** Presets the field at this path of the created resource to [value]; a missing value keeps the creation default. */
    operator fun <V> TypedPath<*, V>.invoke(value: Expr<V, com.typewritermc.expression.MissingPolicy>) {
        val wirePath = path
        require(wirePath !in fields) { "A create action presets each field once." }
        fields[wirePath] = value
    }
}

/**
 * Creates a resource of [type] and links it into [owner], a link field of the presentation subject on the owner side
 * of an ownership relation, such as `BookFields.pages` in a Book presentation. Without an owner the host chooses one,
 * for example the single instance of a realm section. [presets] fill fields of the created resource; building rejects
 * an owner that is not an owning link field of the subject and presets that are not fields of [type].
 */
fun createResource(
    type: TypeDefinitionId,
    owner: TypedPath<*, *>? = null,
    presets: CreateResourceScope.() -> Unit = {},
): PresentationAction {
    val scope = CreateResourceScope().apply(presets)
    return PresentationAction { state ->
        state.createResource(
            created = type,
            owner = owner?.let { BindingRef(path = it.path, bindingId = CONFIGURED_VALUE) },
            presets = scope.fields.toMap(),
        )
    }
}
