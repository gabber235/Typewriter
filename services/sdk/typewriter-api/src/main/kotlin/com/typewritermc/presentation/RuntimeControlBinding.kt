@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.discovery.checkedGeneratedScope
import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.literal
import com.typewritermc.formula.VarDefinition
import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import com.typewritermc.types.unknownVariant
import com.typewritermc.types.use
import skirout.editor.v1.binding.BindingRef
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.presentation.BoundControl
import skirout.editor.v1.presentation.FormulaChoice
import skirout.editor.v1.presentation.GraphDirection
import skirout.editor.v1.presentation.LinkRejectionDisplay
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.PresentationNode
import skirout.editor.v1.presentation.ResourcesLayout
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.ExpressionBindingId
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.presentation.PlainChoice as WirePlainChoice
import skirout.editor.v1.presentation.PresentationProperties as WirePresentationProperties
import skirout.editor.v1.type_catalog.ValuePath as WireValuePath

/**
 * Captures one bound field editor and publishes it once after its configuration finishes.
 * An explicit control and a named presentation reference are mutually exclusive. With neither selected, publication
 * requests the default presentation and preserves the field's binding, decorations, and read or write policy.
 * Nested collection editors receive their slot's binding instead of borrowing the owner's field path.
 *
 * Authoring DSL runtime scope: it composes the build state and every author facing scope it delegates to.
 */
@Suppress("LongParameterList")
internal class RuntimeControlBinding(
    private val state: PresentationBuildState,
    private val target: MutableList<PresentationNode>,
    private val field: String,
    private val fieldBinding: BindingRef,
    private val checked: CheckedPresentationTemplate,
    private val nested: Map<NestedPresentationSlot, NestedPresentationScope>,
    private val selectedPresentation: skirout.editor.v1.type_catalog.PresentationId?,
    private val author: RuntimePresentationBuildScope,
) : Control {
    private var selected: ((BoundControl) -> PresentationElement)? = null
    private var finished = false
    private var label: skirout.editor.v1.expression.ExpressionNode? = null
    private var description: skirout.editor.v1.expression.ExpressionNode? = null
    private var semanticLabel: skirout.editor.v1.expression.ExpressionNode? = null
    private var formulaChoice: FormulaChoice? = null
    private var enabledIf: skirout.editor.v1.expression.ExpressionNode? = null
    private var prefix: PresentationNode? = null
    private var readOnly = false
    private val factories = RuntimeInputConfigurationFactories(state, checked.payloadType())

    override fun label(text: String) {
        label = state.lower(literal(text), TEXT_SLOT)
    }

    override fun label(text: Expr<String, Handled>) {
        label = state.lower(text, TEXT_SLOT)
    }

    override fun description(text: Expr<String, Handled>) {
        description = state.lower(text, TEXT_SLOT)
    }

    override fun semanticLabel(text: Expr<String, Handled>) {
        semanticLabel = state.lower(text, TEXT_SLOT)
    }

    override fun choicesOrFormula(
        formula: String,
        vararg values: PlainChoice,
    ) {
        val wanted =
            requireNotNull((checked.type as? TypeTemplate.NamedWrapper)?.value?.takeIf { it.definition == VarDefinition.id }) {
                "Only a variable can be a formula."
            }
        require(values.isNotEmpty() && values.distinctBy(PlainChoice::id).size == values.size) {
            "Give at least one plain choice, each with an id of its own."
        }
        formulaChoice =
            FormulaChoice(
                formulaLabel = state.lower(literal(formula), TEXT_SLOT),
                values =
                    values.map { choice ->
                        WirePlainChoice(
                            choiceId = choice.id,
                            label = state.lower(literal(choice.label), TEXT_SLOT),
                            value = choice.value?.let { state.lower(it, wanted.arguments.first()) },
                        )
                    },
            )
    }

    override fun enabledIf(condition: Expr<Boolean, Handled>) {
        enabledIf = state.lower(condition, BOOLEAN_SLOT)
    }

    override fun readOnly(value: Boolean) {
        readOnly = value
    }

    override fun icon(id: String) {
        prefix = state.iconNode(id, IconOptions())
    }

    override fun prefix(body: Layout.() -> Unit) {
        prefix = author.presentation(body)
    }

    fun textInput(configure: TextInputScope.() -> Unit) = select(factories.text(author, configure))

    fun <N> numericInput(configure: NumericInputScope<N>.() -> Unit) = select(factories.numeric(author, configure))

    fun toggleInput(configure: ToggleInputScope.() -> Unit) = select(factories.toggle(configure))

    fun durationInput(configure: DurationInputScope.() -> Unit) = select(factories.duration(author, configure))

    fun bytesInput(configure: BytesInputScope.() -> Unit) = select(factories.bytes(author, configure))

    fun <E> enumInput(configure: SelectInputScope<E>.() -> Unit) = select(factories.enum(author, configure))

    fun colorInput(configure: ColorInputScope.() -> Unit) = select(factories.color(author, configure))

    fun dateTimeInput(configure: DateTimeInputScope.() -> Unit) = select(factories.dateTime(author, configure))

    fun <V> selectInput(
        options: List<SelectOption<V>>,
        configure: SelectInputScope<V>.() -> Unit,
    ) = select(factories.select(author, options, configure))

    fun <N> sliderInput(
        minimum: N,
        maximum: N,
        configure: SliderInputScope<N>.() -> Unit,
    ) = select(factories.slider(numberLiteral(minimum), numberLiteral(maximum), configure))

    fun <N> sliderInput(
        minimum: Expr<N, Handled>,
        maximum: Expr<N, Handled>,
        configure: SliderInputScope<N>.() -> Unit,
    ) = select(factories.slider(minimum, maximum, configure))

    fun <V, Row, Key> searchInput(configure: SearchInputScope<V, Row, Key>.() -> Unit) {
        val element =
            state.declare(SEARCH_QUERY, TEXT_SLOT, mayBeMissing = false) { query ->
                val scope = RuntimeSearchInputScope<V, Row, Key>(state, author, checked.type)
                scope.configure()
                scope.finish(query)
            }
        select(element)
    }

    fun <Scope> namedInput(configure: NamedInputScope<Scope>.() -> Unit) {
        val draft = CollectionConfigurationDraft()
        val scope = RuntimeNamedInputScope<Scope>(draft.appearance(state))
        scope.configure()
        val body = nestedPresentation(scope.payload ?: {}, NestedPresentationSlot.Payload)
        val appearance = draft.appearance.toFrozen()
        val content = draft.content.toFrozen()
        select {
            PresentationElement.createNamedInput(
                control = it,
                payloadPresentation = body,
                appearance = appearance,
                content = content,
            )
        }
    }

    fun <Fields : Layout> recordInput(configure: RecordInputScope<Fields>.() -> Unit) {
        val draft = CollectionConfigurationDraft()
        val scope = RuntimeRecordInputScope<Fields>(draft.appearance(state))
        scope.configure()
        val body = nestedPresentation(scope.fields ?: {}, NestedPresentationSlot.Fields)
        val appearance = draft.appearance.toFrozen()
        val content = draft.content.toFrozen()
        select { PresentationElement.createRecordInput(control = it, fieldPresentation = body, appearance = appearance, content = content) }
    }

    fun <Scope> listInput(configure: ListInputScope<Scope>.() -> Unit) {
        val draft = CollectionConfigurationDraft()
        val scope = RuntimeListInputScope<Scope>(draft.appearance(state), draft.operations(state, author), state, draft)
        scope.configure()
        val body = nestedPresentation(scope.items ?: {}, NestedPresentationSlot.Items)
        val appearance = draft.appearance.toFrozen()
        val content = draft.content.toFrozen()
        val add = draft.operations.allowAdd
        val remove = draft.operations.allowRemove
        val reorder = draft.operations.allowReorder
        select {
            PresentationElement.createListInput(
                control = it,
                itemPresentation = body,
                allowAdd = add,
                allowRemove = remove,
                allowReorder = reorder,
                itemBinding = slotBinding("list_item", NestedPresentationSlot.Items),
                indexBinding =
                    skirout.editor.v1.presentation.BindingDeclaration(
                        id = ExpressionBindingId(value = "list_index"),
                        type =
                            com.typewritermc.types
                                .integerScalar(skirout.editor.v1.type_catalog.IntegerWidth.SIGNED_THIRTY_TWO)
                                .template,
                    ),
                appearance = appearance,
                content = content,
            )
        }
    }

    fun <Scope> collectionInput(configure: SetInputScope<Scope>.() -> Unit) {
        val draft = CollectionConfigurationDraft()
        val scope = RuntimeSetInputScope<Scope>(draft.appearance(state), draft.operations(state, author))
        scope.configure()
        val body = nestedPresentation(scope.items ?: {}, NestedPresentationSlot.Items)
        val appearance = draft.appearance.toFrozen()
        val content = draft.content.toFrozen()
        val add = draft.operations.allowAdd
        val remove = draft.operations.allowRemove
        select {
            PresentationElement.createSetInput(
                control = it,
                itemPresentation = body,
                allowAdd = add,
                allowRemove = remove,
                itemBinding = slotBinding("set_item", NestedPresentationSlot.Items),
                appearance = appearance,
                content = content,
            )
        }
    }

    fun <K, V> mapInput(configure: MapInputScope<K, V>.() -> Unit) {
        val draft = CollectionConfigurationDraft()
        val scope = RuntimeMapInputScope<K, V>(state, draft.appearance(state), draft.operations(state, author), draft.content)
        scope.configure()
        val keys = nestedPresentation(scope.keys ?: {}, NestedPresentationSlot.Keys)
        val values = nestedPresentation(scope.values ?: {}, NestedPresentationSlot.Values)
        val appearance = draft.appearance.toFrozen()
        val content = draft.content.toFrozen()
        val add = draft.operations.allowAdd
        val remove = draft.operations.allowRemove
        select {
            PresentationElement.createMapInput(
                control = it,
                keyPresentation = keys,
                valuePresentation = values,
                allowAdd = add,
                allowRemove = remove,
                keyBinding = slotBinding("map_key", NestedPresentationSlot.Keys),
                valueBinding = slotBinding("map_value", NestedPresentationSlot.Values),
                appearance = appearance,
                content = content,
            )
        }
    }

    fun <Scope> nullableInput(configure: NullableInputScope<Scope>.() -> Unit) {
        val scope = RuntimeNullableInputScope<Scope>(state)
        scope.configure()
        val body = nestedPresentation(scope.value ?: {}, NestedPresentationSlot.Values)
        select {
            PresentationElement.createNullableInput(
                control = it,
                valuePresentation = body,
                emptyText = scope.emptyText,
                clearLabel = scope.clearLabel,
            )
        }
    }

    private var resourceOrder: ExpressionNode? = null
    private var resourcesWithWorkspace = false

    fun onlyWithWorkspace() {
        resourcesWithWorkspace = true
    }

    /**
     * Sorts the members by [key], evaluated with each member's link bound. The key has an ordered type (text, a number,
     * boolean, timestamp or duration), compared as value.compare compares; any other key throws.
     */
    fun order(key: ResourceItemScope<*>.() -> Expr<*, Handled>) {
        check(resourceOrder == null) { "A resources layout may declare one order." }
        val scope =
            object : ResourceItemScope<com.typewritermc.types.Resource> {
                override val resource =
                    ResourceExpr<com.typewritermc.types.Resource>(
                        ResourceReadSource.Reference(
                            com.typewritermc.expression.inputExpression<
                                com.typewritermc.types.Ref<Nothing, com.typewritermc.types.Resource>,
                                Handled,
                            >(RESOURCES_ITEM),
                        ),
                    )
            }
        resourceOrder =
            state.declare(RESOURCES_ITEM, memberLink(), mayBeMissing = false) { state.lowerOrderKey(scope.key(), "resources order") }
    }

    fun graph(
        direction: GraphDirection,
        configure: GraphAppearanceScope.() -> Unit,
    ) {
        val draft =
            skirout.editor.v1.presentation.ResourceGraphAppearance
                .partial()
                .toMutable()
        RuntimeGraphAppearanceScope(state, draft).configure()
        require(direction != GraphDirection.UNKNOWN) { "Unknown graph direction." }
        resources(
            ResourcesLayout.createGraph(
                direction = direction,
                appearance = draft.toFrozen(),
            ),
        )
    }

    fun timeline(configure: TimelineAppearanceScope.() -> Unit) {
        val draft =
            skirout.editor.v1.presentation.ResourceTimelineAppearance
                .partial()
                .toMutable()
        RuntimeTimelineAppearanceScope(state, draft).configure()
        resources(ResourcesLayout.createTimeline(appearance = draft.toFrozen()))
    }

    fun grid(
        itemExtent: Double,
        aspectRatio: Double,
        spacing: Spacing,
    ) {
        require(itemExtent.isFinite() && itemExtent > 0) { "Grid item extents must be finite and positive." }
        require(aspectRatio.isFinite() && aspectRatio > 0) { "Grid aspect ratios must be finite and positive." }
        resources(
            ResourcesLayout.createGrid(
                itemExtent = state.lower(literal(itemExtent), DOUBLE_SLOT),
                aspectRatio = state.lower(literal(aspectRatio), DOUBLE_SLOT),
                spacing = state.lower(literal(spacing.pixels), DOUBLE_SLOT),
            ),
        )
    }

    fun list() = resources(ResourcesLayout.LIST)

    fun tree(
        path: com.typewritermc.authoring.TypedPath<*, com.typewritermc.authoring.HierarchyPath>,
        configure: TreeScope.() -> Unit,
    ) {
        val group = com.typewritermc.authoring.HierarchyGroupDefinition.id
        state.type(group.use())
        state.introduce("resources.group", group.template(), mayBeMissing = false) { groupBinding ->
            val scope = RuntimeTreeScope(state, groupBinding)
            scope.configure()
            resources(
                ResourcesLayout.createTree(
                    path = path.path,
                    group = scope.group,
                    groupBinding = groupBinding,
                    connectors = null,
                    initiallyExpanded = scope.initiallyExpanded,
                ),
            )
        }
    }

    private fun resources(layout: ResourcesLayout) {
        require(resourceOrder == null || (layout !is ResourcesLayout.GraphWrapper && layout !is ResourcesLayout.TimelineWrapper)) {
            "Graph and timeline layouts place members by their placements and cannot declare an order."
        }
        select {
            PresentationElement.createResources(
                control = it,
                layout = layout,
                order = resourceOrder,
                itemBinding =
                    skirout.editor.v1.presentation
                        .BindingDeclaration(id = RESOURCES_ITEM, type = memberLink()),
                onlyWithWorkspace = resourcesWithWorkspace,
            )
        }
    }

    /** The link type of one member of the presented link collection. */
    private fun memberLink(): TypeTemplate =
        requireNotNull(checked.itemsOrNull()) { "A resources layout presents a collection of links." }.type

    fun <V> polymorphicInput(configure: PolymorphicInputScope<V>.() -> Unit) {
        val forms = mutableListOf<skirout.editor.v1.presentation.ConcreteTypePresentation>()
        val formScope =
            object : ConcreteForms<V> {
                override fun <Subtype : V> form(
                    type: AppliedPresentation<Subtype>,
                    label: Expr<String, Handled>?,
                ) {
                    state.type(type.type.use)
                    val id =
                        requireNotNull(state.presentationId(type.reference, state.type.rebind(type.type.toTemplate().template))) {
                            "A concrete form presentation must be registered before use."
                        }
                    // Without an authored label the form is named by the readable Skir JSON of its definition id,
                    // a stable spelling that does not depend on Kotlin object formatting.
                    val fallback =
                        skirout.editor.v1.type_catalog.TypeDefinitionId.serializer
                            .toJsonCode(type.type.definition, build.skir.JsonFlavor.READABLE)
                    forms +=
                        skirout.editor.v1.presentation.ConcreteTypePresentation(
                            concreteType = type.type.use,
                            label = state.lower(label ?: literal(fallback), TEXT_SLOT),
                            presentation =
                                state.node(
                                    PresentationElement.createInvocation(
                                        presentationId = id,
                                        arguments = emptyList(),
                                    ),
                                ),
                        )
                }
            }
        val common = InputConfigurationDraft()
        val collection = CollectionConfigurationDraft()
        val scope =
            RuntimePolymorphicInputScope(
                formScope,
                common.appearance(state),
                common.content(state, author),
                collection.appearance(state),
                collection.content,
                state,
            )
        scope.configure()
        val input = common.freeze()
        val appearance = collection.appearance.toFrozen()
        val content = collection.content.toFrozen()
        select {
            PresentationElement.createPolymorphicInput(
                control = it,
                concreteTypes = forms.toList(),
                appearance = appearance,
                content = content,
                inputAppearance = input.appearance,
                inputContent = input.content,
                searchHint = scope.searchHint,
            )
        }
    }

    fun linkInput(
        collection: Boolean,
        source: CollectionSource<*, com.typewritermc.types.ResourceId>?,
        policy: LinkCandidatePolicyId?,
        rejection: LinkRejectionDisplay,
        configure: LinkInputScope.() -> Unit,
    ) {
        source?.let(state::collection)
        val common = InputConfigurationDraft()
        val draft = CollectionConfigurationDraft()
        val scope =
            RuntimeLinkInputScope(
                common.appearance(state),
                common.content(state, author),
                common.popup(state),
                draft.appearance(state),
                draft.content,
                state,
            )
        scope.allowReorder = collection
        scope.configure()
        require(collection || !scope.allowReorder) { "A single link cannot be reordered." }
        val input = common.freeze()
        val appearance = draft.appearance.toFrozen()
        val content = draft.content.toFrozen()
        select {
            PresentationElement.createLinkInput(
                control = it,
                allowReorder = scope.allowReorder,
                candidatePolicy =
                    policy?.let { p ->
                        skirout.editor.v1.presentation
                            .LinkCandidatePolicyId(value = p.value)
                    },
                rejectionDisplay = rejection,
                sourceId = source?.id,
                appearance = appearance,
                content = content,
                inputAppearance = input.appearance,
                inputContent = input.content,
                popup = input.popup,
            )
        }
    }

    /** Declares the binding [id] of a collection editor, typed as the element at [slot]. */
    private fun slotBinding(
        id: String,
        slot: NestedPresentationSlot,
    ) = skirout.editor.v1.presentation
        .BindingDeclaration(id = ExpressionBindingId(value = id), type = checked.nested(slot).type.type)

    private fun <Scope> nestedPresentation(
        block: ControlConfiguration<Scope>,
        slot: NestedPresentationSlot,
    ): PresentationNode? {
        val descriptor = nested[slot] ?: return null
        val children = mutableListOf<PresentationNode>()
        val child = checked.nested(slot)
        val childBinding = fieldBinding.nested(slot, checked, child)
        // An item, key or value of a collection is a binding of its own while its presentation is built.
        val name = "$field.$slot"
        if (childBinding == fieldBinding) return nestedChildren(block, descriptor, children, name, child, childBinding)
        return state.declare(
            childBinding.bindingId,
            child.type.type,
        ) { nestedChildren(block, descriptor, children, name, child, childBinding) }
    }

    private fun <Scope> nestedChildren(
        block: ControlConfiguration<Scope>,
        descriptor: NestedPresentationScope,
        children: MutableList<PresentationNode>,
        name: String,
        child: CheckedPresentationNested,
        childBinding: BindingRef,
    ): PresentationNode? {
        val slot = child.type
        val build = state.scope(children, checked = slot, base = childBinding)
        var childControl: RuntimeControlBinding? = null
        val receiver =
            descriptor.create?.invoke(build) ?: if (Layout::class.java.isAssignableFrom(descriptor.control.java)) {
                build
            } else {
                val handler =
                    RuntimeControlBinding(state, children, name, childBinding, slot, descriptor.nested, null, build)
                childControl = handler
                state.controls.create(descriptor.control, handler)
            }
        state.withTarget(children) { checkedGeneratedScope<Scope>(descriptor.control, receiver).block() }
        childControl?.finishInto(children)
        return children.takeIf(List<PresentationNode>::isNotEmpty)?.let(state::column)
    }

    private fun select(factory: (BoundControl) -> PresentationElement) {
        check(!finished) { "A field presentation is already complete." }
        require(selectedPresentation == null) { "A named presentation reference cannot be combined with an explicit field control." }
        check(selected == null) { "A field presentation may emit one control." }
        selected = factory
    }

    fun finishInto(destination: MutableList<PresentationNode>) {
        check(!finished) { "A field presentation is already complete." }
        val control =
            BoundControl(
                binding = fieldBinding,
                label = label,
                description = description,
                prefix = prefix,
                semanticLabel = semanticLabel,
                formulaChoice = formulaChoice,
            )
        val element =
            selected?.invoke(control)
                ?: PresentationElement.createDefaultPresentation(control = control, presentationId = selectedPresentation)
        publishField(destination, state.node(element, WirePresentationProperties(enabledIf = enabledIf, readOnly = readOnly)))
        finished = true
    }
}

/** Binds each member's link while a resources layout evaluates its order. */
private val RESOURCES_ITEM = ExpressionBindingId(value = "resources_item")

private fun BindingRef.nested(
    slot: NestedPresentationSlot,
    checked: CheckedPresentationTemplate,
    nested: CheckedPresentationNested,
): BindingRef =
    when (slot) {
        NestedPresentationSlot.Payload, NestedPresentationSlot.Fields -> {
            this
        }

        NestedPresentationSlot.Items -> {
            val bindingId =
                when (requireNotNull(nested.collectionKind)) {
                    CollectionKind.LIST -> "list_item"
                    CollectionKind.SET -> "set_item"
                    else -> unknownVariant(nested.collectionKind)
                }
            BindingRef(
                path = WireValuePath(segments = emptyList()),
                bindingId = ExpressionBindingId(value = bindingId),
            )
        }

        NestedPresentationSlot.Keys -> {
            BindingRef(
                path = WireValuePath(segments = emptyList()),
                bindingId = ExpressionBindingId(value = "map_key"),
            )
        }

        NestedPresentationSlot.Values -> {
            if (checked.type is TypeTemplate.NullableWrapper) {
                this
            } else {
                BindingRef(
                    path = WireValuePath(segments = emptyList()),
                    bindingId = ExpressionBindingId(value = "map_value"),
                )
            }
        }
    }
