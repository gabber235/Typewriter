package com.typewritermc.presentation

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.expression.MissingPolicy
import com.typewritermc.expression.children
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.catalog.apply
import com.typewritermc.types.catalog.isNominalSubtype
import com.typewritermc.types.catalog.resolve
import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import skirout.editor.v1.catalog.PresentationDescriptor
import skirout.editor.v1.catalog.PresentationRole
import skirout.editor.v1.catalog.ResourceAppearance
import skirout.editor.v1.catalog.XRaySight
import skirout.editor.v1.catalog.XRayStory
import skirout.editor.v1.expression.ExpressionNode
import skirout.editor.v1.presentation.ConnectionAxis
import skirout.editor.v1.presentation.ConnectionExpressionScope
import skirout.editor.v1.presentation.CrossAxisAlignment
import skirout.editor.v1.presentation.FlexFit
import skirout.editor.v1.presentation.MainAxisAlignment
import skirout.editor.v1.presentation.PresentationAlignment
import skirout.editor.v1.presentation.PresentationAnchorSelector
import skirout.editor.v1.presentation.PresentationTransitionPolicy
import skirout.editor.v1.type_catalog.CollectionKind
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.NamedTypeTemplate
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ResourceMatchTemplate
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse

/**
 * What one presentation build is for: the subject [type], the requested [role], the native classes of published
 * types, and the owner side endpoints of ownership relations, which create actions may link new resources into.
 */
class PresentationBuildBinding(
    val type: CheckedPresentationTemplate,
    val role: PresentationRole,
    internal val nativeTypes: Map<kotlin.reflect.KClass<*>, NamedTypeTemplate> = emptyMap(),
    internal val ownershipEndpoints: Set<EndpointId> = emptySet(),
)

/**
 * How a presentation template reads the catalog it was checked against: the fields, nested slots, payloads and links
 * of its types, which descriptor applies to a type, nominal subtyping, and the [typing] of presentation expressions.
 */
internal interface PresentationTemplateCatalog {
    val typing: PresentationTyping

    fun field(
        parent: TypeTemplate,
        name: String,
    ): TypeTemplate?

    fun nested(
        parent: TypeTemplate,
        slot: NestedPresentationSlot,
    ): PresentationNestedTemplate?

    fun select(
        actual: TypeTemplate,
        descriptors: List<PresentationDescriptor>,
    ): PresentationDescriptor?

    fun payload(parent: TypeTemplate): TypeTemplate

    fun link(parent: TypeTemplate): PresentationLinkTemplate?

    fun isNominalSubtype(
        actual: TypeDefinitionId,
        expected: TypeDefinitionId,
    ): Boolean
}

/** A presentation subject [type], read through the [catalog] it was checked against. */
class CheckedPresentationTemplate internal constructor(
    val type: TypeTemplate,
    private val catalog: PresentationTemplateCatalog,
) {
    internal val typing: PresentationTyping get() = catalog.typing

    internal fun field(name: String): CheckedPresentationTemplate =
        rebind(requireNotNull(catalog.field(type, name)) { "Field $name is not present in $type." })

    internal fun nested(slot: NestedPresentationSlot): CheckedPresentationNested {
        val nested = requireNotNull(catalog.nested(type, slot)) { "Presentation slot $slot is not available for $type." }
        return CheckedPresentationNested(type = rebind(nested.type), collectionKind = nested.collectionKind)
    }

    internal fun rebind(type: TypeTemplate): CheckedPresentationTemplate = CheckedPresentationTemplate(type, catalog)

    /** The field at [name], or null when this type has no such field. */
    internal fun fieldOrNull(name: String): CheckedPresentationTemplate? = catalog.field(type, name)?.let(::rebind)

    /** The item type of this collection type, or null when it is not a collection. */
    internal fun itemsOrNull(): CheckedPresentationTemplate? = catalog.nested(type, NestedPresentationSlot.Items)?.let { rebind(it.type) }

    /** The endpoint and target of this type when it is a link, otherwise null. */
    internal fun link(): PresentationLinkTemplate? = catalog.link(type)

    internal fun isSubtype(
        actual: TypeDefinitionId,
        expected: TypeDefinitionId,
    ): Boolean = actual == expected || catalog.isNominalSubtype(actual, expected)

    internal fun select(descriptors: List<PresentationDescriptor>): PresentationDescriptor? = catalog.select(type, descriptors)

    internal fun payloadType(): TypeTemplate = catalog.payload(type)
}

/** A link type: the endpoint of its relation on the side of the resource holding it, and the resources it may target. */
internal data class PresentationLinkTemplate(
    val endpoint: EndpointId,
    val target: ResourceMatchTemplate,
)

internal data class PresentationNestedTemplate(
    val type: TypeTemplate,
    val collectionKind: CollectionKind? = null,
)

internal data class CheckedPresentationNested(
    val type: CheckedPresentationTemplate,
    val collectionKind: CollectionKind? = null,
)

fun CheckedType.presentationTemplate(): CheckedPresentationTemplate {
    fun resolve(template: TypeTemplate): CheckedType {
        val use =
            when (val applied = template.apply(emptyMap())) {
                is Resolution.Ready -> applied.value
                is Resolution.Invalid -> error("A concrete presentation binding cannot contain free type parameters.")
            }
        return when (val resolved = resolve(use)) {
            is Resolution.Ready -> resolved.value
            is Resolution.Invalid -> error("Presentation type $use is unavailable.")
        }
    }

    val checkedType = this
    return CheckedPresentationTemplate(
        use.toTemplate(),
        object : PresentationTemplateCatalog {
            override val typing = PresentationTyping(checkedType::resolve, com.typewritermc.discovery.OpaqueParameters(emptyList()))

            override fun field(
                parent: TypeTemplate,
                name: String,
            ): TypeTemplate? =
                resolve(parent)
                    .schema.fields
                    .singleOrNull { it.key == name }
                    ?.type
                    ?.toTemplate()

            override fun nested(
                parent: TypeTemplate,
                slot: NestedPresentationSlot,
            ): PresentationNestedTemplate? {
                val checked = resolve(parent)
                return when (slot) {
                    NestedPresentationSlot.Payload, NestedPresentationSlot.Fields -> {
                        PresentationNestedTemplate(parent)
                    }

                    NestedPresentationSlot.Items -> {
                        val representation = checked.schema.representation as? ResolvedRepresentation.SequenceWrapper
                        representation?.let { PresentationNestedTemplate(it.value.item.toTemplate(), it.value.kind) }
                    }

                    NestedPresentationSlot.Keys -> {
                        val representation = checked.schema.representation as? ResolvedRepresentation.MappingWrapper
                        representation?.let { PresentationNestedTemplate(it.value.key.toTemplate()) }
                    }

                    NestedPresentationSlot.Values -> {
                        when (val representation = checked.schema.representation) {
                            is ResolvedRepresentation.MappingWrapper -> {
                                PresentationNestedTemplate(representation.value.value.toTemplate())
                            }

                            else -> {
                                (checked.use as? TypeUse.NullableWrapper)?.let {
                                    PresentationNestedTemplate(
                                        it.value.value.toTemplate(),
                                    )
                                }
                            }
                        }
                    }
                }
            }

            override fun payload(parent: TypeTemplate): TypeTemplate {
                val checked = resolve(parent)
                return (checked.schema.representation as? ResolvedRepresentation.ScalarWrapper)?.let { it.value.kind.template } ?: parent
            }

            override fun link(parent: TypeTemplate): PresentationLinkTemplate? =
                (resolve(parent).schema.representation as? ResolvedRepresentation.LinkWrapper)?.let { link ->
                    PresentationLinkTemplate(link.value.endpoint, link.value.target.toTemplate())
                }

            override fun isNominalSubtype(
                actual: TypeDefinitionId,
                expected: TypeDefinitionId,
            ): Boolean = checkedType.isNominalSubtype(actual, expected)

            override fun select(
                actual: TypeTemplate,
                descriptors: List<PresentationDescriptor>,
            ): PresentationDescriptor? {
                val resolved = resolve(actual)
                return selectMostSpecificDescriptors(
                    descriptors.filter { descriptor -> descriptor.target.matches(resolved) },
                    resolved,
                )
            }
        },
    )
}

interface Layout :
    PresentationContent,
    PresentationData,
    PresentationInteractions,
    PresentationLive,
    PresentationQueries,
    InputAppearanceLayout {
    val role: PresentationRole

    val subject: PresentationSubjectExpressions

    val context: PresentationContextExpressions

    fun clippedRow(
        spacing: Spacing = Spacing.NONE,
        body: Layout.() -> Unit,
    )

    fun row(
        spacing: Spacing = Spacing.NONE,
        main: MainAxisAlignment = MainAxisAlignment.START,
        cross: CrossAxisAlignment = CrossAxisAlignment.CENTER,
        body: AxisLayout.() -> Unit,
    )

    fun column(
        spacing: Spacing = Spacing.NONE,
        main: MainAxisAlignment = MainAxisAlignment.START,
        cross: CrossAxisAlignment = CrossAxisAlignment.CENTER,
        body: AxisLayout.() -> Unit,
    )

    /** A column of what happens one after another, with a line from each child to the next. */
    fun steps(
        spacing: Spacing = Spacing.NONE,
        body: AxisLayout.() -> Unit,
    )

    fun wrap(
        spacing: Spacing = Spacing.NONE,
        runSpacing: Spacing = Spacing.NONE,
        body: Layout.() -> Unit,
    )

    fun grid(
        columns: Int,
        horizontalSpacing: Spacing = Spacing.NONE,
        verticalSpacing: Spacing = Spacing.NONE,
        body: Layout.() -> Unit,
    )

    /**
     * Paints children over each other. Children declared directly flow: they size the stack and sit at [alignment],
     * top start by default. [StackLayout.positioned] children are placed by insets relative to the stack.
     */
    fun stack(
        alignment: PresentationAlignment? = null,
        body: StackLayout.() -> Unit,
    )

    fun section(
        border: PresentationBorder? = null,
        header: HeaderScope.() -> Unit = {},
        body: Layout.() -> Unit,
    )

    fun container(
        style: ContainerStyle,
        body: Layout.() -> Unit,
    )

    fun align(
        alignment: PresentationAlignment,
        body: Layout.() -> Unit,
    )

    /**
     * Constrains [body] in logical pixels. An exact [width] or [height] overrides the matching bounds; an absent
     * bound leaves the incoming constraint.
     *
     * Authoring DSL: each parameter is an optional layout property authors name at the call site.
     */
    @Suppress("LongParameterList")
    fun size(
        width: Double? = null,
        height: Double? = null,
        minimumWidth: Double? = null,
        maximumWidth: Double? = null,
        minimumHeight: Double? = null,
        maximumHeight: Double? = null,
        body: Layout.() -> Unit,
    )

    /** Paints [body] transformed by [style]; layout and hit testing keep its untransformed bounds. */
    fun transform(
        style: TransformStyle,
        body: Layout.() -> Unit,
    )

    fun padding(
        insets: PresentationInsets,
        body: Layout.() -> Unit,
    )

    fun tabs(
        initial: String? = null,
        body: TabsScope.() -> Unit,
    )

    /**
     * Shows several collections of links that say together which resources count as one list. [emptyText] says what to do
     * while they hold nothing.
     */
    fun selection(
        emptyText: String? = null,
        rules: SelectionScope.() -> Unit,
    )

    fun adaptiveLeading(configure: AdaptiveLeadingScope.() -> Unit)

    fun slot(id: String)

    fun part(
        key: PresentationPartKey<*>,
        body: (Layout.() -> Unit)? = null,
    )

    fun shape(
        key: PresentationShapeKey<*>,
        shape: PresentationShape,
    )

    /** Tells [value] for [key], or that there is none when null. */
    fun <Value : Any> aboutValue(
        key: AboutKey<*, Value>,
        value: Expr<Value, MissingPolicy>?,
    )

    /** Shows [body] with what the nearest type tells for [key], and nothing when it has none. */
    fun <Value : Any> withAbout(
        key: AboutKey<*, Value>,
        body: Layout.(Expr<Value, Handled>) -> Unit,
    )

    /**
     * The ground the presented resource lies on, in its accent and with its icon once more large and faint. It fills its
     * place, and keeps [body] in the middle and away from its edges.
     */
    fun resourceGround(
        outline: PresentationShapeSource? = null,
        body: Layout.() -> Unit,
    )

    /** The icon of the presented resource, as large as its place gives it without a [size]. */
    fun resourceMark(size: Expr<Double, Handled>? = null)

    /**
     * What the presented resource is called, above the line its type tells for [detail]. Words get larger and take more
     * lines where there is room, and whoever points at a resource reads the whole of a [title] that was cut short.
     */
    fun resourceLabel(
        title: Expr<String, Handled>,
        detail: AboutKey<*, String>? = About.summary,
    )

    /**
     * What the editor evaluated the presented resource's display declaration to, with the name of its type. Generated
     * resource presentation scopes expose it as `appearance`.
     */
    fun resourceAppearance(): Expr<ResourceAppearance, Handled>

    /** What the X-ray knows of the presented resource. Only [xray] reads it, as no other place has one. */
    @GeneratedSdkApi
    fun xraySight(): Expr<XRaySight, Handled>

    /** All that the X-ray tells about the presented resource. Only [XRayCard] reads it, as no other place has one. */
    @GeneratedSdkApi
    fun xrayStory(): Expr<XRayStory, Handled>

    fun divider(configure: DividerAppearanceScope.() -> Unit = {})

    fun spacer(
        width: Expr<Double, Handled>? = null,
        height: Expr<Double, Handled>? = null,
    )

    fun anchors(
        configure: AnchorScope.() -> Unit,
        body: Layout.() -> Unit,
    )

    fun connectionLayer(
        configure: ConnectionsScope.() -> Unit,
        body: Layout.() -> Unit,
    )

    fun node(
        id: String,
        properties: PresentationProperties = PresentationProperties(),
        header: HeaderScope.() -> Unit = {},
        body: Layout.() -> Unit,
    )

    fun remainingFields(configure: RemainingFields.() -> Unit = {})
}

interface AxisLayout : Layout {
    fun fixed(body: Layout.() -> Unit)

    fun flexible(
        flex: Int = 1,
        fit: FlexFit = FlexFit.LOOSE,
        body: Layout.() -> Unit,
    )
}

/** The children of a [Layout.stack]. Children declared directly flow; these are placed by insets. */
interface StackLayout : Layout {
    /**
     * Places [body] by insets and sizes in logical pixels relative to the stack. At most two of [start], [end] and
     * [width] apply horizontally, and at most two of [top], [bottom] and [height] vertically. [transition] animates
     * changes of the insets and sizes.
     *
     * Authoring DSL: each parameter is an optional layout property authors name at the call site.
     */
    @Suppress("LongParameterList")
    fun positioned(
        top: PresentationNumber? = null,
        start: PresentationNumber? = null,
        end: PresentationNumber? = null,
        bottom: PresentationNumber? = null,
        width: PresentationNumber? = null,
        height: PresentationNumber? = null,
        transition: PresentationTransitionPolicy? = null,
        body: Layout.() -> Unit,
    )

    /** Fills the whole stack with [body]. */
    fun fill(body: Layout.() -> Unit) =
        positioned(top = number(0.0), start = number(0.0), end = number(0.0), bottom = number(0.0), body = body)
}

interface RemainingFields {
    fun exclude(part: PresentationPartKey<*>)

    fun exclude(field: PresentedField<*, *>)
}

/** Spacing around content on each side. */
data class PresentationInsets(
    val start: Spacing,
    val top: Spacing,
    val end: Spacing,
    val bottom: Spacing,
) {
    companion object {
        /** The same [spacing] on every side. */
        fun all(spacing: Spacing): PresentationInsets = PresentationInsets(spacing, spacing, spacing, spacing)
    }
}

sealed interface PresentationBorder {
    data class All(
        val width: Double,
        val color: PresentationColor,
    ) : PresentationBorder {
        init {
            require(width.isFinite() && width >= 0) { "Border width must be finite and nonnegative." }
        }
    }

    data class Sides(
        val top: Side? = null,
        val start: Side? = null,
        val end: Side? = null,
        val bottom: Side? = null,
    ) : PresentationBorder

    data class Side(
        val width: Double,
        val color: PresentationColor,
    ) {
        init {
            require(width.isFinite() && width >= 0) { "Border width must be finite and nonnegative." }
        }
    }
}

data class ContainerStyle(
    val background: PresentationColor? = null,
    val foreground: PresentationColor? = null,
    val border: PresentationBorder? = null,
    val radius: PresentationRadius = PresentationRadius.None,
    /**
     * The outline its content is cut off along, a rectangle with [radius] corners when null. [PaperSheet] and [ColorWash]
     * have their own corners, so [radius] does not apply to them.
     */
    val shape: PresentationShapeSource? = null,
    /** Animates changes of the colors, border and shadows; they apply at once when null. */
    val transition: PresentationTransitionPolicy? = null,
    /** Painted below the container in declaration order. */
    val shadows: List<PresentationShadow> = emptyList(),
)

sealed interface PresentationRadius {
    data object None : PresentationRadius

    data object Small : PresentationRadius

    data object Medium : PresentationRadius

    data object Large : PresentationRadius

    data class Custom(
        val value: Expr<Double, Handled>,
    ) : PresentationRadius
}

data class PresentationProperties(
    val enabledIf: Expr<Boolean, Handled>? = null,
    val readOnly: Boolean = false,
)

interface AdaptiveLeadingScope {
    fun leading(body: Layout.() -> Unit)

    fun center(body: Layout.() -> Unit)

    fun suffix(body: Layout.() -> Unit)

    fun padding(value: PresentationInsets)

    fun compactPadding(value: PresentationInsets)

    fun gap(value: Spacing)

    fun minimumCenterWidth(value: Double)
}

data class PresentationOffset(
    val x: Expr<Double, Handled>,
    val y: Expr<Double, Handled>,
)

interface AnchorPointScope {
    fun groups(vararg ids: String)

    fun alignment(value: PresentationAlignment)

    fun offset(value: PresentationOffset)

    fun visibleIf(condition: Expr<Boolean, Handled>)

    fun exportToParent(value: Boolean = true)
}

sealed interface ConnectorPath {
    data object Straight : ConnectorPath

    data class Orthogonal(
        val bendPosition: Expr<Double, Handled>,
    ) : ConnectorPath

    data class Curved(
        val sourceControlOffset: PresentationOffset,
        val targetControlOffset: PresentationOffset,
    ) : ConnectorPath
}

sealed interface ConnectorBundlePath {
    data class Orthogonal(
        val axis: ConnectionAxis,
        val bendPosition: Expr<Double, Handled>,
    ) : ConnectorBundlePath

    data object Fan : ConnectorBundlePath
}

sealed interface ConnectorEndpointMarker {
    data class Arrow(
        val size: Expr<Double, Handled>,
    ) : ConnectorEndpointMarker

    data class Circle(
        val diameter: Expr<Double, Handled>,
    ) : ConnectorEndpointMarker
}

data class ConnectorStyle(
    val color: PresentationColor,
    val width: Expr<Double, Handled>,
    val cornerRadius: Expr<Double, Handled>,
    val startMarker: ConnectorEndpointMarker? = null,
    val endMarker: ConnectorEndpointMarker? = null,
)

data class ConnectorMarker(
    val node: Layout.() -> Unit,
    val position: Expr<Double, Handled>,
    val alignToPath: Expr<Boolean, Handled>,
    val scope: ConnectionExpressionScope = ConnectionExpressionScope.LAYER,
)

interface ConnectionScope {
    fun source(value: PresentationAnchorSelector)

    fun target(value: PresentationAnchorSelector)

    fun path(value: ConnectorPath)

    fun style(value: ConnectorStyle)

    fun marker(value: ConnectorMarker)

    fun visibleIf(condition: Expr<Boolean, Handled>)
}

interface ConnectionBundleScope {
    fun source(value: PresentationAnchorSelector)

    fun targets(value: PresentationAnchorSelector)

    fun path(value: ConnectorBundlePath)

    fun trunkStyle(value: ConnectorStyle)

    fun branchStyle(value: ConnectorStyle)

    fun trunkMarker(value: ConnectorMarker)

    fun branchMarker(value: ConnectorMarker)

    fun visibleIf(condition: Expr<Boolean, Handled>)
}

/** Resource identity observed outside editable fields, absent for plain values. */
class PresentationSubjectExpressions(
    val identifier: Expr<com.typewritermc.types.ResourceId, com.typewritermc.expression.MayBeMissing>,
)

/** Read only observations from the surface hosting this presentation. */
interface PresentationContextExpressions {
    /** Reads [key], declaring it as a context input of the presentation being built. */
    fun <Value : Any> read(key: PresentationContextKey<Value>): Expr<Value, com.typewritermc.expression.MayBeMissing>
}
