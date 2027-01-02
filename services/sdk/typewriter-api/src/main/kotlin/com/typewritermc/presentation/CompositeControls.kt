package com.typewritermc.presentation

import com.typewritermc.authoring.HierarchyPath
import com.typewritermc.authoring.TypedPath
import com.typewritermc.dsl.TypewriterDsl
import com.typewritermc.expression.Expr
import com.typewritermc.expression.Handled
import com.typewritermc.types.Resource
import skirout.editor.v1.presentation.ControlDensity
import skirout.editor.v1.presentation.GraphDirection
import skirout.editor.v1.presentation.LinkRejectionDisplay
import skirout.editor.v1.type_catalog.NamedTypeUse

/** Settings shared by collection editors without changing item identity or writes. */
@TypewriterDsl
interface CollectionAppearanceScope {
    fun itemSpacing(value: Spacing)

    fun itemPadding(value: PresentationInsets)

    fun itemSurface(value: ContainerStyle)
}

interface CollectionOperationAppearanceScope {
    fun operationTooltip(value: String)

    fun operationTooltip(value: Expr<String, Handled>)

    fun operationDensity(value: ControlDensity)
}

@TypewriterDsl
interface CollectionEmptyTextScope {
    fun emptyText(value: String)

    fun emptyText(value: Expr<String, Handled>)
}

interface CollectionAddContentScope {
    fun addLabel(value: String)

    fun addLabel(value: Expr<String, Handled>)

    fun addIcon(
        id: String,
        options: IconOptions = IconOptions(),
    )

    /** Buttons below the items that say what each adds, instead of one plain button beside the name. */
    fun additions(body: AdditionsScope.() -> Unit)
}

/** The ways to add an item, each with a button of its own. What adding one means goes in `about`. */
@TypewriterDsl
interface AdditionsScope {
    /** Adds an item that starts as its type says. */
    fun plain(
        label: String,
        icon: String = "material-symbols:add-rounded",
        about: String? = null,
    )

    /** Lets the creator choose what the new item links to first. Only for items that hold one link each. */
    fun existing(
        label: String,
        icon: String = "material-symbols:add-link-rounded",
        about: String? = null,
    )

    /** Creates something the new item links to, beside what holds the items. Only for items that hold one link each. */
    fun created(
        label: String,
        icon: String = "material-symbols:add-rounded",
        about: String? = null,
    )
}

interface ChooseContentScope {
    fun chooseLabel(value: String)

    fun chooseLabel(value: Expr<String, Handled>)

    fun chooseIcon(
        id: String,
        options: IconOptions = IconOptions(),
    )
}

interface CollectionOperationScope :
    CollectionOperationAppearanceScope,
    CollectionEmptyTextScope,
    CollectionAddContentScope {
    fun allowAdd(value: Boolean)

    fun allowRemove(value: Boolean)

    fun empty(body: Layout.() -> Unit)

    fun removeLabel(value: String)

    fun removeLabel(value: Expr<String, Handled>)

    fun removeIcon(
        id: String,
        options: IconOptions = IconOptions(),
    )
}

interface ListInputScope<ItemScope> :
    CollectionAppearanceScope,
    CollectionOperationScope {
    fun allowReorder(value: Boolean)

    fun reorderIcon(
        id: String,
        options: IconOptions = IconOptions(),
    )

    fun items(body: ItemScope.() -> Unit)
}

interface SetInputScope<ItemScope> :
    CollectionAppearanceScope,
    CollectionOperationScope {
    fun items(body: ItemScope.() -> Unit)
}

interface MapInputScope<KeyScope, ValueScope> :
    CollectionAppearanceScope,
    CollectionOperationScope {
    fun keyLabel(value: String)

    fun keyLabel(value: Expr<String, Handled>)

    fun valueLabel(value: String)

    fun valueLabel(value: Expr<String, Handled>)

    fun keys(body: KeyScope.() -> Unit)

    fun values(body: ValueScope.() -> Unit)
}

interface RecordInputScope<Fields : Layout> : CollectionAppearanceScope {
    fun fields(body: Fields.() -> Unit)
}

interface NamedInputScope<PayloadScope> : CollectionAppearanceScope {
    fun payload(body: PayloadScope.() -> Unit)
}

interface NullableInputScope<ValueScope> : CollectionEmptyTextScope {
    fun clearLabel(value: String)

    fun clearLabel(value: Expr<String, Handled>)

    fun value(body: ValueScope.() -> Unit)
}

interface PolymorphicInputScope<V> :
    ConcreteForms<V>,
    InputAppearanceScope,
    InputContentScope,
    CollectionAppearanceScope,
    CollectionOperationAppearanceScope,
    ChooseContentScope {
    fun searchHint(value: String)

    fun searchHint(value: Expr<String, Handled>)
}

interface LinkInputScope :
    InputAppearanceScope,
    InputContentScope,
    PopupAppearanceScope,
    CollectionAppearanceScope,
    CollectionOperationAppearanceScope,
    CollectionEmptyTextScope,
    CollectionAddContentScope,
    ChooseContentScope {
    fun allowReorder(value: Boolean)

    fun unlinkIcon(
        id: String,
        options: IconOptions = IconOptions(),
    )

    fun unlinkLabel(value: String)

    fun unlinkLabel(value: Expr<String, Handled>)
}

/** Appearance of a graph of resources. */
@TypewriterDsl
interface GraphAppearanceScope {
    fun cellSize(value: Double)

    fun cellSize(value: Expr<Double, Handled>)

    fun edgeColor(value: PresentationColor)

    fun cardPadding(value: PresentationInsets)
}

/** Appearance of a timeline of resources. */
@TypewriterDsl
interface TimelineAppearanceScope {
    fun rulerHeight(value: Double)

    fun trackPadding(value: Double)

    fun laneHeight(value: Double)

    fun laneGap(value: Double)

    fun headerPadding(value: Double)

    fun headerColor(value: PresentationColor)

    fun rulerColor(value: PresentationColor)

    fun trackColor(value: PresentationColor)

    fun alternateTrackColor(value: PresentationColor)

    fun gridMinorColor(value: PresentationColor)

    fun gridMajorColor(value: PresentationColor)

    fun textMutedColor(value: PresentationColor)
}

interface RecordControl<Fields : Layout> : Control {
    fun recordInput(configure: RecordInputScope<Fields>.() -> Unit = {})
}

interface ListControl<ItemScope> : Control {
    fun listInput(configure: ListInputScope<ItemScope>.() -> Unit = {})
}

/**
 * Lays out the resources of a link field, such as Page.elements or Library.books. Every member renders through its
 * item presentation, and adding or removing members edits the link. Call one layout function; [order] sorts the
 * members of any layout except graph and timeline, which place members by their placement.
 */
interface ResourcesControl<R : Resource> : ListControl<LinkControl<R>> {
    /** Sorts members by [key], evaluated for each member; without it members keep link order. */
    fun order(key: ResourceItemScope<R>.() -> Expr<*, Handled>)

    /**
     * Leaves out every member that has no page to open: one whose type declares no presentation with the role
     * `WORKSPACE`, itself or through a parent type. An inspector, a navigator or an item is no page. It works for every
     * layout. What is left out stays linked and keeps working, and can still be found and referred to.
     *
     * The outline of a book and the shelf of the library always show every member. A navigator or workspace with this
     * option therefore gets the general tree or grid instead, without what those two add, such as the sorting of a shelf.
     */
    fun onlyWithWorkspace()

    /** Places members on a graph by their graph placement, with edges from the relations among them. */
    fun graph(
        direction: GraphDirection,
        configure: GraphAppearanceScope.() -> Unit = {},
    )

    /** Places members on a timeline by their timeline placement. */
    fun timeline(configure: TimelineAppearanceScope.() -> Unit = {})

    /** Shows members as cards at most [itemExtent] wide with the given [aspectRatio], [spacing] apart. */
    fun grid(
        itemExtent: Double = 200.0,
        aspectRatio: Double = 1.0,
        spacing: Spacing = Spacing(12.0),
    )

    /** Shows members as rows. */
    fun list()

    /** Groups members by a hierarchy path field; dropping onto a group rewrites that field. */
    fun tree(
        path: TypedPath<R, HierarchyPath>,
        configure: TreeScope.() -> Unit = {},
    )
}

/** One member of a resources layout. */
@TypewriterDsl
interface ResourceItemScope<R : Resource> {
    val resource: ResourceExpr<R>
}

/** Configures a tree of resources grouped by a hierarchy path. */
@TypewriterDsl
interface TreeScope {
    /** Header of each group; [TreeGroupScope.group] exposes its path, name and members. */
    fun group(body: TreeGroupScope.() -> Unit)

    /** Whether groups start expanded. */
    fun initiallyExpanded(value: Boolean)
}

/** The header of one tree group. */
interface TreeGroupScope : Layout {
    val group: HierarchyGroupExpressions
}

/**
 * The group a tree header renders: its full [path], last path segment as [name], and member resources. Like any
 * field of a record value, each may be missing.
 */
class HierarchyGroupExpressions internal constructor(
    val path: Expr<HierarchyPath, com.typewritermc.expression.MayBeMissing>,
    val name: Expr<String, com.typewritermc.expression.MayBeMissing>,
    val members: Expr<List<com.typewritermc.types.ResourceId>, com.typewritermc.expression.MayBeMissing>,
)

interface SetControl<ItemScope> : Control {
    fun collectionInput(configure: SetInputScope<ItemScope>.() -> Unit = {})
}

interface MapControl<KeyScope, ValueScope> : Control {
    fun mapInput(configure: MapInputScope<KeyScope, ValueScope>.() -> Unit = {})
}

interface NullableControl<ValueScope> : Control {
    fun nullableInput(configure: NullableInputScope<ValueScope>.() -> Unit = {})
}

interface PolymorphicControl<V> : Control {
    /**
     * Lets the creator choose the concrete type of a value, and edit it. With forms, only those are offered. Without any,
     * a value of an open type offers every record type the catalog knows for it, also one another extension adds, each in
     * its own default presentation.
     */
    fun polymorphicInput(configure: PolymorphicInputScope<V>.() -> Unit = {})
}

interface ConcreteForms<V> {
    fun <Subtype : V> form(
        type: AppliedPresentation<Subtype>,
        label: Expr<String, Handled>? = null,
    )
}

interface LinkControl<R : Resource> : Control {
    fun linkInput(
        source: CollectionSource<*, com.typewritermc.types.ResourceId>? = null,
        policy: LinkCandidatePolicyId? = null,
        rejection: LinkRejectionDisplay = LinkRejectionDisplay.HIDDEN,
        configure: LinkInputScope.() -> Unit = {},
    )
}

interface LinkCollectionControl<R : Resource> : Control {
    fun linkInput(
        source: CollectionSource<*, com.typewritermc.types.ResourceId>? = null,
        policy: LinkCandidatePolicyId? = null,
        rejection: LinkRejectionDisplay = LinkRejectionDisplay.HIDDEN,
        configure: LinkInputScope.() -> Unit = {},
    )
}

@JvmInline
value class LinkCandidatePolicyId(
    val value: String,
)

data class AppliedPresentation<V>(
    val type: NamedTypeUse,
    val reference: PresentationReference,
)
