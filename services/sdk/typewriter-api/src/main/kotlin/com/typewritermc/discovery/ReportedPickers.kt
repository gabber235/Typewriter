@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.discovery

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.presentation.CONFIGURED_VALUE
import com.typewritermc.presentation.DefaultPresentationRuntime
import com.typewritermc.presentation.PresentationBuildBinding
import com.typewritermc.presentation.PresentationBuildResult
import com.typewritermc.presentation.PresentationProvider
import com.typewritermc.presentation.SEARCH_QUERY
import com.typewritermc.presentation.TEXT_SLOT
import com.typewritermc.presentation.of
import com.typewritermc.types.canonicalText
import com.typewritermc.types.namedTemplate
import com.typewritermc.types.template
import com.typewritermc.types.use
import skirout.editor.v1.binding.BindingRef
import skirout.editor.v1.catalog.PresentationDescriptor
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.catalog.PresentationTarget
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.presentation.AxisChild
import skirout.editor.v1.presentation.AxisChildrenElement
import skirout.editor.v1.presentation.AxisChildrenLayout
import skirout.editor.v1.presentation.BindingDeclaration
import skirout.editor.v1.presentation.BoundControl
import skirout.editor.v1.presentation.ChildrenElement
import skirout.editor.v1.presentation.CrossAxisAlignment
import skirout.editor.v1.presentation.MainAxisAlignment
import skirout.editor.v1.presentation.PopupSide
import skirout.editor.v1.presentation.PresentationDependencies
import skirout.editor.v1.presentation.PresentationElement
import skirout.editor.v1.presentation.PresentationNode
import skirout.editor.v1.presentation.SearchControl
import skirout.editor.v1.presentation.SearchProvider
import skirout.editor.v1.presentation.SearchSelectionMode
import skirout.editor.v1.presentation.TextContent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ExpressionBindingId
import skirout.editor.v1.type_catalog.PresentationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValuePath

/**
 * An editor for each type in [reported] that picks from what the servers have. A type one of [presentations] already
 * edits keeps that editor, and one that only holds a reported value keeps its fields below the picker. The artifact that
 * declares the type owns the picker, as it does what reports the type.
 */
internal fun reportedPickers(
    reported: ReportedKeys,
    declarations: List<OwnedTypeDeclaration>,
    presentations: List<OwnedPresentation>,
): List<OwnedPresentation> {
    val edited =
        presentations
            .filter { PresentationRole.INSPECTOR in it.descriptor.roles }
            .mapNotNullTo(mutableSetOf()) { (it.descriptor.target as? PresentationTarget.NamedWrapper)?.value?.definition }
    return declarations
        .filter { it.definition.id !in edited }
        .mapNotNull { declared ->
            val type = declared.definition.id
            if (type == EngineDefinition.id) return@mapNotNull picker(ServerChoice.SERVER, declared.origin)
            reported.choice(type)?.let { picker(ServerChoice(it.type, it.isKey), declared.origin) }
        }
}

/** Values of [type] that are chosen from what the servers of a realm say. */
private class ServerChoice(
    val type: TypeDefinitionId,
    /** Whether a value is nothing more than what is chosen, so it has no fields of its own to show. */
    val isWhole: Boolean,
    val placeholder: String = "Choose from the servers",
    val empty: String = "No server lists such a value",
) {
    companion object {
        /** A server itself. */
        val SERVER = ServerChoice(EngineDefinition.id, isWhole = true, "Choose a server", "This realm has no such server")
    }
}

private fun picker(
    choice: ServerChoice,
    origin: ProviderOrigin,
): OwnedPresentation =
    OwnedPresentation(
        origin = origin,
        descriptor =
            PresentationDescriptor.of(
                id = PresentationId(namespace = origin.artifact.value, name = "reported ${choice.type.canonicalText}"),
                owner = origin.owner,
                target = PresentationTarget.NamedWrapper(choice.type.namedTemplate()),
                roles = setOf(PresentationRole.INSPECTOR),
                priority = 0,
            ),
        provider =
            object : PresentationProvider {
                override fun build(binding: PresentationBuildBinding): PresentationBuildResult {
                    val search = PresentationNode.partial(nodeId = "reported", element = choice.search())
                    if (choice.isWhole) {
                        return PresentationBuildResult(search, PresentationDependencies.partial(types = listOf(choice.type.use())))
                    }
                    val fields = DefaultPresentationRuntime().build(binding) { it.remainingFields() }
                    return fields.copy(
                        layout = PresentationNode.partial(nodeId = "reported_fields", element = column(search, fields.layout)),
                        dependencies =
                            fields.dependencies
                                .toMutable()
                                .also { it.types = (it.types + choice.type.use()).distinct() }
                                .toFrozen(),
                    )
                }
            },
    )

private fun column(vararg nodes: PresentationNode): PresentationElement =
    PresentationElement.ChildrenWrapper(
        ChildrenElement.ColumnWrapper(
            AxisChildrenElement(
                children = nodes.map(AxisChild::FixedWrapper),
                layout =
                    AxisChildrenLayout(
                        spacing = 8.0,
                        mainAxisAlignment = MainAxisAlignment.START,
                        crossAxisAlignment = CrossAxisAlignment.STRETCH,
                        clipOverflow = false,
                        joined = false,
                    ),
            ),
        ),
    )

private fun ServerChoice.search(): PresentationElement =
    PresentationElement.SearchInputWrapper(
        SearchControl.partial(
            control = BoundControl.partial(binding = BindingRef(path = ValuePath(segments = emptyList()), bindingId = CONFIGURED_VALUE)),
            selectionMode = SearchSelectionMode.SINGLE,
            queryBinding = BindingDeclaration(id = SEARCH_QUERY, type = TEXT_SLOT),
            summaryBinding = BindingDeclaration(id = ExpressionBindingId(value = "search_summary"), type = type.template()),
            maximumExtent = ExpressionNode.LiteralWrapper(DataValue.FloatWrapper(POPUP_EXTENT)),
            provider = SearchProvider.createReported(type = type),
            placeholder = text(placeholder),
            // The fields below already show a value that has any.
            summary =
                PresentationNode
                    .partial(
                        nodeId = "reported_summary",
                        element = PresentationElement.TextWrapper(TextContent.partial(value = text(placeholder))),
                    ).takeUnless { isWhole },
            popupSide = PopupSide.AUTOMATIC,
            emptyText = text(empty),
        ),
    )

private fun text(value: String) = ExpressionNode.LiteralWrapper(DataValue.StringValueWrapper(value))

private const val POPUP_EXTENT = 400.0
