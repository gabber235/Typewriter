import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "portable_resources_interaction_scope.freezed.dart";

/// How a resources element arranges its members.
enum PortableResourcesLayoutKind { graph, timeline, grid, list, tree }

/// The members one resources element lays out, as an application sees them.
@freezed
abstract class PortableResourcesView with _$PortableResourcesView {
  const factory PortableResourcesView({
    required List<PortableResourceMember> members,
    required PortablePresentationScope scope,
    required PortableResourcesLayoutKind layout,

    /// The link field the members are linked at, when the binding has one.
    skir.ValueLocation? location,
  }) = _PortableResourcesView;
}

/// What an application adds to the graph of a resources element.
@freezed
abstract class PortableGraphCompanion with _$PortableGraphCompanion {
  const factory PortableGraphCompanion({
    /// Lets a person draw, lead and cut the lines.
    GraphLinking? linking,

    /// Lights up the graph.
    PortableGraphLights? lights,

    /// What is wrong with the members, beyond what their own values tell.
    @Default(<skir.ResourceId, List<PortablePresentationDiagnostic>>{})
    Map<skir.ResourceId, List<PortablePresentationDiagnostic>> problems,
  }) = _PortableGraphCompanion;
}

/// What stands under a member of a graph while a trail shows on it.
typedef PortableGraphNote = Widget? Function(
  BuildContext context,
  skir.ResourceId member,
);

/// Builds a graph with the trail of what something took through the members. The
/// trail changes often, so this listens to it by itself, and the members stay
/// as they are.
typedef PortableGraphLights = Widget Function(
  Widget Function(GraphTrail? trail, PortableGraphNote? noteOf) graph,
);

/// One group of a tree layout: the hierarchy path [field] its members are
/// grouped by, the group's [path], and every member at or below it.
@freezed
abstract class PortableResourcesGroup with _$PortableResourcesGroup {
  const factory PortableResourcesGroup({
    required skir.ValuePath field,
    required String path,
    required String name,
    required List<PortableResourceMember> members,
  }) = _PortableResourcesGroup;
}

/// The resources a person carries, first the one under the pointer.
@freezed
abstract class PortableArrivals with _$PortableArrivals {
  const factory PortableArrivals({
    required List<skir.ResourceId> resources,

    /// Where on the first the pointer is, from 0 to 1 on each side.
    required Offset grip,

    /// Those among them that others can lie on, so they cover nothing.
    @Default(<skir.ResourceId>{}) Set<skir.ResourceId> carrying,
  }) = _PortableArrivals;
}

/// How a layout takes part in what is selected.
@freezed
abstract class PortableResourcesSelection with _$PortableResourcesSelection {
  const factory PortableResourcesSelection({
    /// What selecting the member [resource] selects.
    required SelectableIdentifier Function(skir.ResourceId resource) of,

    /// Receives the members that a box touches.
    required void Function(
      BuildContext context,
      Iterable<skir.ResourceId> resources,
    )
    onBoxed,

    /// What is selected now, to bring it into sight.
    required ValueListenable<List<SelectableIdentifier>> selected,
  }) = _PortableResourcesSelection;
}

/// Lets an application supply member interaction, such as selection, opening,
/// dragging and dropping, without coupling portable UI to its resource
/// identities or editing workspace. Without this scope members only report
/// activation through the presentation's open callback, and groups, graph
/// canvases and link fields render as they are.
class PortableResourcesInteractionScope extends InheritedWidget {
  const PortableResourcesInteractionScope({
    required this.itemBuilder,
    required this.layoutBuilder,
    required super.child,
    this.groupBuilder,
    this.draggedMember,
    this.canvasBuilder,
    this.arrivals,
    this.graphCompanion,
    this.onGraphCentered,
    this.edgeBuilder,
    this.linkFieldBuilder,
    this.selection,
    super.key,
  });

  /// Wraps one rendered member. [child] already shows the member's item
  /// presentation; the builder adds interaction and its visual state.
  final Widget Function(
    BuildContext context,
    PortableResourcesView view,
    PortableResourceMember member,
    Widget child,
  )
  itemBuilder;

  /// Wraps a whole layout, for example to install shared shortcuts.
  final Widget Function(
    BuildContext context,
    PortableResourcesView view,
    Widget child,
  )
  layoutBuilder;

  /// Wraps a tree group header.
  final Widget Function(
    BuildContext context,
    PortableResourcesView view,
    PortableResourcesGroup group,
    Widget header,
  )?
  groupBuilder;

  /// Which one resource a drag with this data holds and where the pointer is,
  /// so that lists and grids make room for it. Null for anything else.
  final ({skir.ResourceId resource, Offset pointer})? Function(Object data)?
  draggedMember;

  /// Wraps the plane of a graph or timeline layout, where a drop can come to
  /// stand on its [ground].
  final Widget Function(
    BuildContext context,
    PortableResourcesView view,
    GraphGround ground,
    Widget canvas,
  )?
  canvasBuilder;

  /// What a person carries over the plane of [view] that is not on it yet.
  final PortableArrivals? Function(
    BuildContext context,
    PortableResourcesView view,
  )?
  arrivals;

  /// What the application adds to a graph layout with these lines.
  final PortableGraphCompanion? Function(
    BuildContext context,
    PortableResourcesView view,
    List<PortableResourceEdge> edges,
  )?
  graphCompanion;

  /// Hears what a person looks at in the middle of a graph layout, in grid
  /// units, and null when the layout leaves.
  final void Function(PortableResourcesView view, Offset? center)?
  onGraphCentered;

  /// The handle on a link of a graph layout, by which a person selects it.
  final Widget Function(
    BuildContext context,
    PortableResourcesView view,
    PortableResourceEdge edge,
  )?
  edgeBuilder;

  /// Wraps a control that edits the links at [location].
  final Widget Function(
    BuildContext context,
    skir.ValueLocation location,
    Widget control,
  )?
  linkFieldBuilder;

  /// The selection, for layouts that take part in it themselves instead of
  /// through [itemBuilder], such as a timeline.
  final PortableResourcesSelection? selection;

  static PortableResourcesInteractionScope? maybeOf(
    BuildContext context,
  ) => context
      .dependOnInheritedWidgetOfExactType<PortableResourcesInteractionScope>();

  /// Wraps [control] through the nearest scope's [linkFieldBuilder] when
  /// [scope] lets people edit the links at [location]. A disabled or read only
  /// control is returned as it is, so it never receives dropped resources.
  static Widget wrapLinkField(
    BuildContext context,
    PortablePresentationScope scope,
    skir.ValueLocation location,
    Widget control,
  ) {
    if (!scope.enabled || scope.readOnly) return control;
    return maybeOf(context)?.linkFieldBuilder
            ?.call(context, location, control) ??
        control;
  }

  /// The same interactions around [child].
  PortableResourcesInteractionScope around(Widget child) =>
      PortableResourcesInteractionScope(
        itemBuilder: itemBuilder,
        layoutBuilder: layoutBuilder,
        groupBuilder: groupBuilder,
        draggedMember: draggedMember,
        canvasBuilder: canvasBuilder,
        arrivals: arrivals,
        graphCompanion: graphCompanion,
        onGraphCentered: onGraphCentered,
        edgeBuilder: edgeBuilder,
        linkFieldBuilder: linkFieldBuilder,
        selection: selection,
        child: child,
      );

  @override
  bool updateShouldNotify(PortableResourcesInteractionScope oldWidget) =>
      itemBuilder != oldWidget.itemBuilder ||
      layoutBuilder != oldWidget.layoutBuilder ||
      groupBuilder != oldWidget.groupBuilder ||
      draggedMember != oldWidget.draggedMember ||
      canvasBuilder != oldWidget.canvasBuilder ||
      arrivals != oldWidget.arrivals ||
      graphCompanion != oldWidget.graphCompanion ||
      edgeBuilder != oldWidget.edgeBuilder ||
      linkFieldBuilder != oldWidget.linkFieldBuilder ||
      selection != oldWidget.selection;
}

/// Lets what is around a resources layout choose which members show and in
/// which order, such as a search above it. The edited order stays as it is.
class PortableMemberArrangement extends InheritedWidget {
  const PortableMemberArrangement({
    required this.arrange,
    required super.child,
    super.key,
  });

  final List<PortableResourceMember> Function(
    List<PortableResourceMember> members,
  )
  arrange;

  static List<PortableResourceMember> of(
    BuildContext context,
    List<PortableResourceMember> members,
  ) =>
      context
          .dependOnInheritedWidgetOfExactType<PortableMemberArrangement>()
          ?.arrange(members) ??
      members;

  @override
  bool updateShouldNotify(PortableMemberArrangement old) =>
      arrange != old.arrange;
}
