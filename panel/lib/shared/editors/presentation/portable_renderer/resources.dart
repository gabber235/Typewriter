part of "../portable_presentation_renderer.dart";

/// Lays out the members of a resources element in its declared layout. Every
/// member renders through its item presentation, or the host chrome when its
/// type declares none. Geometry changes return through the resources host; an
/// application interaction scope can wrap members and layouts without taking
/// over portable presentation policy.
extension _PortableResourcesRendering on PortablePresentationNodeRenderer {
  Widget _renderResources(
    BuildContext context,
    skir.ResourcesElement element,
    PortablePresentationScope childScope,
  ) {
    final host = switch (childScope.host) {
      final PortableResourcesHost value => value,
      _ => null,
    };
    if (host == null) {
      return _diagnostic("The resources binding is unavailable");
    }
    final projection = _shownBy(
      element,
      childScope.answer(
        (#projectResources, childScope.location(element.control.binding)),
        () => host.projectResources(
          element.control.binding,
          context: childScope.invocation,
        ),
      ),
      childScope,
    );
    if (projection.problem case final message?) return _diagnostic(message);
    final members = _orderedMembers(element, projection.members, childScope);
    if (members == null) {
      return _diagnostic("The resources order is unavailable");
    }
    final view = PortableResourcesView(
      members: PortableMemberArrangement.of(context, members),
      scope: childScope,
      location: childScope.location(element.control.binding),
      layout: switch (element.layout) {
        skir.ResourcesLayout_graphWrapper() =>
          PortableResourcesLayoutKind.graph,
        skir.ResourcesLayout_timelineWrapper() =>
          PortableResourcesLayoutKind.timeline,
        skir.ResourcesLayout_gridWrapper() => PortableResourcesLayoutKind.grid,
        skir.ResourcesLayout_treeWrapper() => PortableResourcesLayoutKind.tree,
        _ => PortableResourcesLayoutKind.list,
      },
    );
    final layout = switch (element.layout) {
      skir.ResourcesLayout_graphWrapper(:final value) => _renderResourceGraph(
        context,
        value,
        projection,
        view,
        host,
      ),
      skir.ResourcesLayout_timelineWrapper(:final value) =>
        _renderResourceTimeline(
          context,
          value,
          projection,
          view,
          (shown) => _orderedMembers(
            element,
            _shownBy(element, shown, childScope).members,
            childScope,
          ),
          element.control.binding,
          host,
        ),
      skir.ResourcesLayout_gridWrapper(:final value) => _renderResourceGrid(
        value,
        element,
        view,
      ),
      skir.ResourcesLayout_treeWrapper(:final value) => _ResourceTree(
        layout: value,
        view: view,
      ),
      _ => _ResourceList(view: view, element: element),
    };
    return PortableResourcesInteractionScope.maybeOf(context)
            ?.layoutBuilder(context, view, layout) ??
        layout;
  }

  /// [projection] without the members [element] leaves out, and without the
  /// edges that would lead to them.
  PortableResourcesProjection _shownBy(
    skir.ResourcesElement element,
    PortableResourcesProjection projection,
    PortablePresentationScope scope,
  ) {
    if (!element.onlyWithWorkspace) return projection;
    final members = [
      for (final member in projection.members)
        if (scope.catalog?.shows(
              element,
              member.resourceProjection.configuration,
            ) ??
            false)
          member,
    ];
    final shown = {for (final member in members) member.resource};
    return PortableResourcesProjection(
      members: members,
      edges: [
        for (final edge in projection.edges)
          if (shown.contains(edge.source) && shown.contains(edge.target)) edge,
      ],
      timeline: projection.timeline,
      problem: projection.problem,
    );
  }

  /// Members sorted by the element's order key in `value.compare` order,
  /// keeping link order between equal keys and missing keys last. Null when
  /// a key cannot be evaluated or two keys have no common order.
  List<PortableResourceMember>? _orderedMembers(
    skir.ResourcesElement element,
    List<PortableResourceMember> members,
    PortablePresentationScope scope,
  ) {
    final order = element.order;
    if (order == null) return members;
    final keys = <skir.ResourceId, skir.DataValue?>{};
    for (final member in members) {
      final evaluated = scope
          .declare(element.itemBinding, member.link)
          .evaluate(order);
      switch (evaluated) {
        case PortableExpressionAvailable(:final value):
          keys[member.resource] = value;
        case PortableExpressionUnavailable():
          keys[member.resource] = null;
        case PortableExpressionFailed():
          return null;
      }
    }
    final indexed = members.indexed.toList();
    try {
      indexed.sort((left, right) {
        final compared = _compareOrderKeys(
          keys[left.$2.resource],
          keys[right.$2.resource],
        );
        return compared != 0 ? compared : left.$1.compareTo(right.$1);
      });
    } on skir.PortableOperationFailure {
      return null;
    }
    return [for (final (_, member) in indexed) member];
  }

  Widget _renderResourceGraph(
    BuildContext context,
    skir.GraphResourcesLayout layout,
    PortableResourcesProjection projection,
    PortableResourcesView view,
    PortableResourcesHost host,
  ) {
    final childScope = view.scope;
    final sides = switch (layout.direction.kind) {
      skir.GraphDirection_kind.rightToLeftConst => (
        EdgeSide.left,
        EdgeSide.right,
      ),
      skir.GraphDirection_kind.topToBottomConst => (
        EdgeSide.bottom,
        EdgeSide.top,
      ),
      skir.GraphDirection_kind.bottomToTopConst => (
        EdgeSide.top,
        EdgeSide.bottom,
      ),
      _ => (EdgeSide.right, EdgeSide.left),
    };
    final appearance = layout.appearance;
    final cellSize = appearance?.cellSize == null
        ? 50.0
        : _number(childScope, appearance!.cellSize);
    if (cellSize == null || !cellSize.isFinite || cellSize <= 0) {
      return _diagnostic("Graph cell size must be finite and positive");
    }
    final edgeColor =
        _color(context, childScope, appearance?.edgeColor) ??
        Theme.of(context).colorScheme.outline;
    final cardPadding = appearance?.cardPadding == null
        ? null
        : _presentationInsets(appearance!.cardPadding);
    final members = view.members;
    // Moving one here would move it on the page that is its home.
    final visiting = {
      for (final member in members)
        if (member.visiting) member.resource.value,
    };
    final interactions = PortableResourcesInteractionScope.maybeOf(context);
    final selectableFor = interactions?.selection?.of;
    final exits = {for (final member in members) member.resource: member.exits};
    return Builder(
      builder: (context) {
        final companion = interactions?.graphCompanion?.call(
          context,
          view,
          projection.edges,
        );
        List<PortablePresentationDiagnostic> problemsOf(
          PortableResourceMember member,
        ) => [
          ...member.resourceProjection.diagnostics,
          ...?companion?.problems[member.resource],
        ];
        // The light on it changes often, and none of this does then.
        final data = GraphData(
          cellSize: cellSize,
          elements: [
            for (final (index, member) in members.indexed)
              GraphElement(
                id: GraphIdentifier(member.resource.value),
                x: member.graph?.x ?? 0,
                y: member.graph?.y ?? index * 2,
                width: member.graph?.width ?? 4,
                height: member.graph?.height ?? 1,
                carries: member.carries,
                color: member.appearance.accentColor,
                sketch: _sketchOf(
                  context,
                  member,
                  view,
                  mark: problemColor(problemsOf(member)),
                ),
                builder: (_) => _memberPart(
                  view,
                  member,
                  problems: problemsOf(member),
                  around: switch (cardPadding) {
                    final padding? => (child) => Padding(
                      padding: padding,
                      child: child,
                    ),
                    null => null,
                  },
                  aroundIs: cardPadding,
                ),
              ),
          ],
          edges: [
            for (final edge in projection.edges)
              GraphEdge(
                id: edge.id,
                source: GraphIdentifier(edge.source.value),
                target: GraphIdentifier(edge.target.value),
                color: edgeColor,
                sourceSide: sides.$1,
                targetSide: sides.$2,
                sourceAt: outletPlace(
                  edge.outlet,
                  among: exits[edge.source] ?? const [],
                ),
                label: switch (edge.share) {
                  final share? => "${(share * 100).round()}%",
                  // The way it goes when all is well needs no name.
                  null when edge.outlet == exits[edge.source]?.firstOrNull =>
                    null,
                  null => switch (edge.outlet) {
                    final outlet? => outletWords(outlet),
                    null => null,
                  },
                },
                handle: switch (interactions?.edgeBuilder) {
                  final edgeBuilder? => (context) => edgeBuilder(
                    context,
                    view,
                    edge,
                  ),
                  null => null,
                },
              ),
          ],
        );
        Widget lit(GraphTrail? trail, PortableGraphNote? noteOf) => Graph(
          selectableFor: selectableFor == null
              ? null
              : (id) => selectableFor(skir.ResourceId(value: id.id)),
          onViewportCenterChanged: switch (interactions?.onGraphCentered) {
            final centered? => (center) => centered(view, center),
            null => null,
          },
          linking: companion?.linking,
          trail: trail,
          noteOf: switch (noteOf) {
            final noteOf? => (context, id) => noteOf(
              context,
              skir.ResourceId(value: id.id),
            ),
            null => null,
          },
          canvasBuilder: interactions?.canvasBuilder == null
              ? null
              : (context, ground, canvas) =>
                    interactions!.canvasBuilder!(context, view, ground, canvas),
          arrivals: switch (interactions?.arrivals) {
            final arrivals? => () => switch (arrivals(context, view)) {
              final brought? => _landing(host, brought),
              null => null,
            },
            null => null,
          },
          data: data,
          onElementsMoved: childScope.enabled && !childScope.readOnly
              ? (changes) {
                  _reportResourcesWrite(
                    childScope,
                    host.moveGraphNodes([
                      for (final change in changes)
                        if (!visiting.contains(change.id.id))
                          PortableGraphPositionChange(
                            skir.ResourceId(value: change.id.id),
                            change.x,
                            change.y,
                          ),
                    ], context: childScope.invocation),
                  );
                }
              : null,
          onElementsResized: childScope.enabled && !childScope.readOnly
              ? (changes) {
                  _reportResourcesWrite(
                    childScope,
                    host.resizeGraphNodes([
                      for (final change in changes)
                        if (!visiting.contains(change.id.id))
                          PortableGraphSizeChange(
                            skir.ResourceId(value: change.id.id),
                            change.width,
                            change.height,
                          ),
                    ], context: childScope.invocation),
                  );
                }
              : null,
        );
        final graph = companion?.lights?.call(lit) ?? lit(null, null);
        if (members.isNotEmpty) return graph;
        return Stack(
          fit: StackFit.passthrough,
          children: [
            graph,
            Positioned.fill(
              child: IgnorePointer(
                child: Center(
                  child: _EmptyPlane(
                    hint: childScope.enabled && !childScope.readOnly
                        ? "What you create stands here as a card. Drag from "
                              "the edge of a card to say what comes next."
                        : null,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _renderResourceTimeline(
    BuildContext context,
    skir.TimelineResourcesLayout layout,
    PortableResourcesProjection projection,
    PortableResourcesView view,
    List<PortableResourceMember>? Function(PortableResourcesProjection) order,
    skir.BindingRef binding,
    PortableResourcesHost host,
  ) {
    final childScope = view.scope;
    final interactions = PortableResourcesInteractionScope.maybeOf(context);
    final onBoxed = interactions?.selection?.onBoxed;
    final style = layout.appearance == null
        ? null
        : _resourceTimelineStyle(context, childScope, layout.appearance!);
    return HookBuilder(
      builder: (context) {
        final takes = useValueNotifier(false);
        // What a person carries over it has its row and its frames already.
        final brought = useValueListenable(takes)
            ? interactions?.arrivals?.call(context, view)?.resources
            : null;
        final shown = brought == null
            ? projection
            : host.projectResources(
                binding,
                context: childScope.invocation,
                arrivals: brought,
              );
        final tracks = [
          for (final member
              in (brought == null ? null : order(shown)) ?? view.members)
            TimelineTrack(
              id: TimelineIdentifier(member.resource.value),
              arrives: brought?.contains(member.resource) ?? false,
              header: (context) => _resourceTimelineHeader(
                context,
                member,
                view,
                stands: !(brought?.contains(member.resource) ?? false),
              ),
              elements: [
                for (final cue in shown.timeline[member.resource] ?? const [])
                  ?_timelineElement(context, cue, childScope, null),
              ],
            ),
        ];
        final timeline = Timeline(
          selected: interactions?.selection?.selected,
          onBoxed: onBoxed == null
              ? null
              : (touched) => onBoxed(context, [
                  for (final id in touched) skir.ResourceId(value: id.id),
                ]),
          data: TimelineData(tracks: tracks),
          style: style,
          canOwn: (owner, element) => host.canOwn(
            skir.ResourceId(value: owner.id),
            skir.ResourceId(value: element.id),
          ),
          onElementsCommited: childScope.enabled && !childScope.readOnly
              ? (changes) async {
                  // It keeps showing where they were put until this is settled.
                  await _writeResources(
                    childScope,
                    host.moveTimelineElements([
                      for (final change in changes)
                        PortableTimelineChange(
                          skir.ResourceId(value: change.id.id),
                          change.startFrame,
                          change.endFrame,
                          owner: switch (change.owner) {
                            final owner? => skir.ResourceId(value: owner.id),
                            null => null,
                          },
                        ),
                    ], context: childScope.invocation),
                  );
                }
              : null,
        );
        final plane = Stack(
          fit: StackFit.expand,
          children: [
            timeline,
            if (tracks.isEmpty)
              IgnorePointer(
                child: Center(
                  child: _EmptyPlane(
                    hint: childScope.enabled && !childScope.readOnly
                        ? "Every track you create gets a row. What happens on "
                              "it stands along the frames."
                        : null,
                  ),
                ),
              ),
          ],
        );
        return interactions?.canvasBuilder?.call(
              context,
              view,
              // A row has no place but its order.
              GraphGround(landingAt: (_) => null, takes: takes),
              plane,
            ) ??
            plane;
      },
    );
  }

  /// A track header: the member through its item presentation and the
  /// application's member interaction, like every other layout.
  Widget _resourceTimelineHeader(
    BuildContext context,
    PortableResourceMember member,
    PortableResourcesView view, {
    required bool stands,
  }) {
    final wrapped = KeyedSubtree(
      key: ValueKey(member.resource),
      child: stands
          ? _memberPart(view, member)
          : IgnorePointer(child: _resourceItem(context, member, view)),
    );
    // Track headers can be narrower than what a type draws itself, which keeps
    // a usable width and is clipped instead of overflowing. A card fits always.
    return _isCard(view, member)
        ? wrapped
        : ConstraintsTransformBox(
            alignment: AlignmentDirectional.centerStart,
            clipBehavior: Clip.hardEdge,
            constraintsTransform: (constraints) => constraints.copyWith(
              minWidth: 0,
              maxWidth: max(constraints.maxWidth, _minimumTrackItemWidth),
            ),
            child: wrapped,
          );
  }

  Widget _renderResourceGrid(
    skir.GridResourcesLayout layout,
    skir.ResourcesElement element,
    PortableResourcesView view,
  ) {
    final scope = view.scope;
    final extent = _number(scope, layout.itemExtent);
    final ratio = _number(scope, layout.aspectRatio);
    final spacing = _number(scope, layout.spacing);
    if (extent == null || !extent.isFinite || extent <= 0) {
      return _diagnostic("Grid item extents must be finite and positive");
    }
    if (ratio == null || !ratio.isFinite || ratio <= 0) {
      return _diagnostic("Grid aspect ratios must be finite and positive");
    }
    if (spacing == null || !spacing.isFinite || spacing < 0) {
      return _diagnostic("Grid spacing must be finite and nonnegative");
    }
    if (view.members.isEmpty) return const _EmptyResources();
    return LayoutBuilder(
      builder: (context, constraints) {
        final bounded = constraints.hasBoundedHeight;
        final dragged = PortableResourcesInteractionScope.maybeOf(context)
            ?.draggedMember;
        return _inOrder(
          context,
          view.members,
          SortableGrid<Object>(
            // A page opens where it was left.
            key: bounded ? const PageStorageKey("members") : null,
            keys: [
              for (final member in view.members) ValueKey(member.resource),
            ],
            scrolls: bounded,
            padding: EdgeInsets.all(spacing).copyWith(
              bottom: max(spacing, MediaQuery.paddingOf(context).bottom),
            ),
            extent: extent * _Magnified.scaleOf(context),
            aspectRatio: ratio,
            spacing: spacing,
            onMove: _moveIn(view, element),
            dragged: dragged == null
                ? null
                : (data) => _draggedOf(view, dragged(data)),
            builder: (context, index) {
              final member = view.members[index];
              return _memberPart(
                view,
                member,
                around: (child) => _Magnified(child: child),
              );
            },
          ),
        );
      },
    );
  }
}

/// Lays [child] out for the usual size of text and draws it larger when a
/// person reads larger text. What a card holds has sizes of its own, and the
/// words would no longer fit between them if only the text grew.
class _Magnified extends StatelessWidget {
  const _Magnified({required this.child});

  final Widget child;

  static double scaleOf(BuildContext context) =>
      _textScaleOf(context).clamp(1, 2);

  static double _textScaleOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(16) / 16;

  @override
  Widget build(BuildContext context) {
    final scale = scaleOf(context);
    if (scale == 1) return child;
    return LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        child: SizedBox.fromSize(
          size: constraints.biggest / scale,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(_textScaleOf(context) / scale),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Tells the order of [members] in [child], where an app can select them.
Widget _inOrder(
  BuildContext context,
  List<PortableResourceMember> members,
  Widget child,
) {
  final selectableFor = PortableResourcesInteractionScope.maybeOf(context)
      ?.selection
      ?.of;
  return selectableFor == null
      ? child
      : SelectionOrder(
          groups: [
            [for (final member in members) selectableFor(member.resource)],
          ],
          child: child,
        );
}

/// Draws [member] with the interaction of the application, as a part of its own,
/// so the others stay as they are when only it changes. [around] stands between
/// the two, and is the same for the same [aroundIs].
Widget _memberPart(
  PortableResourcesView view,
  PortableResourceMember member, {
  List<PortablePresentationDiagnostic>? problems,
  Widget Function(Widget child)? around,
  Object? aroundIs,
}) => PortablePart(
  scope: view.scope,
  shows: [member, problems, view.layout, aroundIs],
  builder: (context, scope) {
    final own = view.copyWith(scope: scope);
    final item = _resourceItem(context, member, own, problems: problems);
    return _wrapResourceItem(context, own, member, around?.call(item) ?? item);
  },
);

/// Renders [member] through its item presentation, or the host chrome for its
/// layout when its type declares none.
Widget _resourceItem(
  BuildContext context,
  PortableResourceMember member,
  PortableResourcesView view, {
  List<PortablePresentationDiagnostic>? problems,
}) {
  final parent = view.scope;
  final projected = member.resourceProjection;
  // The lines of a sidebar all look the same, whatever they stand for.
  final navigates = parent.role == skir.PresentationRole.navigator;
  final selected = navigates ? null : _itemOf(view, member);
  final card = _isCard(view, member);
  final composed = card || view.layout != PortableResourcesLayoutKind.graph
      ? null
      : _composedCard(context, member, view);
  final content = switch (selected) {
    _ when card => _besideNode(
      view,
      member,
      selected,
      _resourceNode(parent, member, problems ?? projected.diagnostics),
    ),
    SelectedEditorPresentation() when composed != null => _framed(
      context,
      member,
      composed,
      _withSummaryProblem(
        problems ?? projected.diagnostics,
        composed.scope.summary.problem,
      ),
      PortablePresentationNodeRenderer(
        node: selected.material.layout,
        scope: composed.scope,
        fillAvailableSpace: true,
      ),
    ),
    SelectedEditorPresentation() => _WrittenItem(
      member: member,
      view: view,
      read: selected,
    ),
    ConflictingEditorPresentation(:final candidates) => _diagnostic(
      "The item has ${candidates.length} conflicting presentations",
    ),
    UnavailableEditorPresentation(:final presentation) => _diagnostic(
      "Presentation ${presentation.namespace}:${presentation.name} is unavailable",
    ),
    _ => ResourceItemChrome(
      appearance: member.appearance,
      density: switch (view.layout) {
        PortableResourcesLayoutKind.grid => ResourceItemDensity.card,
        PortableResourcesLayoutKind.graph => ResourceItemDensity.node,
        _ when navigates => ResourceItemDensity.navigation,
        _ => ResourceItemDensity.row,
      },
    ),
  };
  return PortableDiagnosticSource(
    diagnostics: projected.diagnostics,
    diagnosticFallback: projected.diagnosticFallback,
    observations: [
      PortableDiagnosticObservation(
        target: PortableDiagnosticTarget.value(
          skir.ValueLocation(resource: member.resource, path: editorRootPath),
        ),
        value: projected.value,
      ),
    ],
    child: navigates || card || composed != null
        ? content
        : _ItemRing(child: content),
  );
}

/// An item as it is read, and as it is written while somebody writes on it.
class _WrittenItem extends StatelessWidget {
  const _WrittenItem({
    required this.member,
    required this.view,
    required this.read,
  });

  final PortableResourceMember member;
  final PortableResourcesView view;
  final SelectedEditorPresentation read;

  @override
  Widget build(BuildContext context) {
    final projected = member.resourceProjection;
    final written = PresentationInteractionScope.of(context).writing
        ? view.scope.catalog?.selectPresentation(
            projected.configuration,
            skir.PresentationRole.itemEditor,
          )
        : null;
    final shown = written is SelectedEditorPresentation ? written : read;
    return PortablePresentationNodeRenderer(
      node: shown.material.layout,
      scope: view.scope.forResourcePresentation(projected, shown),
      fillAvailableSpace:
          view.layout == PortableResourcesLayoutKind.graph ||
          view.layout == PortableResourcesLayoutKind.grid,
    );
  }
}

/// An item presentation that lies on the ground of its resource, or gives
/// itself a shape, and with that says it is a card on the page. [box] is what
/// it fills itself with then.
typedef _ComposedCard = ({
  PortablePresentationScope scope,
  skir.ContainerLayout? box,
  PresentationOutline outline,
});

/// The card [member] draws itself, or null when it is drawn in another way or
/// has a problem, which its own presentation shows.
_ComposedCard? _composedCard(
  BuildContext context,
  PortableResourceMember member,
  PortableResourcesView view,
) {
  final selected = _itemOf(view, member);
  if (selected is! SelectedEditorPresentation) return null;
  final ground = _cardGround(selected.material.layout);
  if (ground == null) return null;
  final scope = view.scope.forResourcePresentation(
    member.resourceProjection,
    selected,
  );
  try {
    return switch (ground) {
      skir.PresentationElement_containerWrapper(:final value) => (
        scope: scope,
        box: value,
        outline: _outlineOf(context, value, scope, member.flow)!,
      ),
      skir.PresentationElement_resourceGroundWrapper(:final value) => (
        scope: scope,
        box: null,
        outline: PresentationOutline(
          shape: scope.givenShape(value.shape),
          flow: member.flow,
        ),
      ),
      _ => null,
    };
  } on PresentationValueFailure {
    return null;
  }
}

/// The outermost ground of a resource in [node], or container that gives itself
/// a shape.
skir.PresentationElement? _cardGround(skir.PresentationNode node) {
  switch (node.element) {
    case final skir.PresentationElement_resourceGroundWrapper ground:
      return ground;
    case final skir.PresentationElement_containerWrapper box
        when box.value.shape is skir.PresentationContainerShape_ownWrapper ||
            box.value.shape is skir.PresentationContainerShape_partWrapper:
      return box;
    default:
  }
  for (final child in node.presentationBodyNodes) {
    if (_cardGround(child) case final found?) return found;
  }
  return null;
}

Widget _framed(
  BuildContext context,
  PortableResourceMember member,
  _ComposedCard card,
  List<PortablePresentationDiagnostic> problems,
  Widget child,
) => Semantics(
  container: true,
  hint: problemWords(problems),
  child: ResourceCardFrame(
    outline: card.outline,
    ink: _colorsOf(context, member, card).ink,
    problems: problems,
    child: CardEnds(flow: card.outline.flow, child: child),
  ),
);

/// What a card fills itself with, and the color of what it says on that.
({Color ground, Color ink}) _colorsOf(
  BuildContext context,
  PortableResourceMember member,
  _ComposedCard card,
) {
  final look = AccentGround.of(context, member.appearance.accentColor);
  final own = (ground: look.ground, ink: look.content);
  final box = card.box;
  if (box == null) return own;
  try {
    final fill = switch (box.backgroundColor) {
      final color? => PresentationValueEnvironment.of(
        context,
        appearance: Surface.appearanceOf(context),
      ).resolve(color, card.scope),
      null => null,
    };
    return (
      ground: fill ?? own.ground,
      ink: fill == null && box.foregroundColor == null
          ? own.ink
          : (fill ?? own.ground).on(context),
    );
  } on PresentationValueFailure {
    return own;
  }
}

/// What [member] looks like when it is too far away to read.
GraphSketch _sketchOf(
  BuildContext context,
  PortableResourceMember member,
  PortableResourcesView view, {
  Color? mark,
}) {
  if (member.carries) {
    return groundSketch(context, member.appearance, mark: mark);
  }
  if (member.authoringOnly) {
    return sheetSketch(context, member.appearance, mark: mark);
  }
  final sketch = ResourceNode.sketchOf(
    context,
    member.appearance,
    flow: member.flow,
    mark: mark,
  );
  if (_isCard(view, member)) return sketch;
  final card = _composedCard(context, member, view);
  if (card == null) return sketch;
  final (:ground, :ink) = _colorsOf(context, member, card);
  return sketch.copyWith(shape: card.outline, ground: ground, ink: ink);
}

/// Shows where the keyboard is, close around the item whatever it looks like.
/// An item presentation says nothing about it.
class _ItemRing extends StatelessWidget {
  const _ItemRing({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ShapeRing(
    shown: PresentationInteractionScope.of(context).focused,
    child: child,
  );
}

EditorPresentationSelection? _itemOf(
  PortableResourcesView view,
  PortableResourceMember member,
) => view.scope.catalog?.selectPresentation(
  member.resourceProjection.configuration,
  skir.PresentationRole.item,
);

/// Whether [member] is drawn as a card of the panel. A type that says how it
/// looks itself, or how a piece of its card looks on a graph, is drawn that
/// way. What it only takes over from a wider type says less than this card can.
bool _isCard(PortableResourcesView view, PortableResourceMember member) {
  final graph = view.layout == PortableResourcesLayoutKind.graph;
  if (!graph && view.layout != PortableResourcesLayoutKind.timeline) {
    return false;
  }
  final type = member.resourceProjection.configuration;
  final selected = _itemOf(view, member);
  if (_hasOwnItem(selected, type)) return false;
  return !graph ||
      selected is! SelectedEditorPresentation ||
      !view.scope.catalog!.changesPieces(type, selected);
}

bool _hasOwnItem(
  EditorPresentationSelection? selected,
  skir.TypeSelection type,
) => switch (selected) {
  SelectedEditorPresentation(:final descriptor) => switch (descriptor.target) {
    skir.PresentationTarget_namedWrapper(:final value) =>
      value.definition == type.definition,
    _ => false,
  },
  // Its problem has to be seen.
  ConflictingEditorPresentation() || UnavailableEditorPresentation() => true,
  _ => false,
};

Widget _resourceNode(
  PortablePresentationScope parent,
  PortableResourceMember member,
  List<PortablePresentationDiagnostic> problems,
) {
  final projected = member.resourceProjection;
  final (:value, :problem) = parent.forResource(projected).summary;
  return ResourceNode(
    appearance: member.appearance,
    named:
        parent.catalog?.isNamed(projected.configuration, member.appearance) ??
        true,
    summary: value,
    flow: member.flow,
    problems: _withSummaryProblem(problems, problem),
  );
}

/// The [node] of [member] on a graph, with what its presentation puts beside it.
Widget _besideNode(
  PortableResourcesView view,
  PortableResourceMember member,
  EditorPresentationSelection? selected,
  Widget node,
) {
  if (view.layout != PortableResourcesLayoutKind.graph ||
      selected is! SelectedEditorPresentation) {
    return node;
  }
  final layout = selected.material.layout;
  if (layout.partsBesideGround.isEmpty) return node;
  return _DrawnGround(
    ground: node,
    child: PortablePresentationNodeRenderer(
      node: layout,
      scope: view.scope.forResourcePresentation(
        member.resourceProjection,
        selected,
      ),
      fillAvailableSpace: true,
    ),
  );
}

/// Gives the ground of a resource in [child] a card that is drawn already.
class _DrawnGround extends InheritedWidget {
  const _DrawnGround({required this.ground, required super.child});

  final Widget ground;

  static Widget? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DrawnGround>()?.ground;

  @override
  bool updateShouldNotify(_DrawnGround old) => ground != old.ground;
}

/// A summary nobody can read is one more thing that is wrong with a card.
List<PortablePresentationDiagnostic> _withSummaryProblem(
  List<PortablePresentationDiagnostic> problems,
  String? problem,
) => problem == null
    ? problems
    : [
        ...problems,
        PortablePresentationDiagnostic(
          code: "summary_unavailable",
          message: problem,
          severity: skir.DiagnosticSeverity.warning,
        ),
      ];

extension _ResourceParts on PortablePresentationScope {
  /// The one line the type of the presented resource tells about it.
  ({String? value, String? problem}) get summary => line(aboutSummaryId);

  /// The words its type tells for [key].
  ({String? value, String? problem}) line(skir.PresentationPartId key) {
    final (:value, :problem) = about(key);
    return (value: value?.authoredString?.nullIfEmpty, problem: problem);
  }

  skir.ResourceAppearance get _shownAppearance =>
      resourceAppearanceFrom(
        bindings[presentationSubjectAppearanceBindingId]?.value,
      ) ??
      (throw const PresentationValueFailure(
        "Only the presentation of a resource can show its appearance",
      ));
}

extension _PortableResourceParts on PortablePresentationNodeRenderer {
  Widget _renderResourceGround(
    BuildContext context,
    skir.ResourceGroundElement element,
    PortablePresentationScope childScope,
  ) {
    if (_DrawnGround.of(context) case final drawn?) return drawn;
    final appearance = childScope._shownAppearance;
    final look = AccentGround.of(context, appearance.accentColor);
    return ResourceGround(
      appearance: appearance,
      outline: PresentationOutline(
        shape: childScope.givenShape(element.shape),
        flow: CardEnds.of(context),
      ),
      child: Surface(
        color: look.ground,
        foreground: look.content,
        secondaryForeground: look.contentSecondary,
        child: PortablePresentationNodeRenderer(
          node: element.child,
          scope: childScope,
        ),
      ),
    );
  }

  Widget _renderResourceMark(
    skir.ResourceMarkElement element,
    PortablePresentationScope childScope,
  ) => ResourceMark(
    appearance: childScope._shownAppearance,
    size: _displayDimension(childScope, element.size, positive: true),
  );

  Widget _renderResourceLabel(
    skir.ResourceLabelElement element,
    PortablePresentationScope childScope,
  ) {
    final appearance = childScope._shownAppearance;
    final type = childScope.configuredSelection;
    return switch (_string(childScope, element.title)) {
      _ResolvedFailure(:final message) => _diagnostic(message),
      _ResolvedValue(value: final title) => () {
        final named =
            title != appearance.name ||
            type == null ||
            (childScope.catalog?.isNamed(type, appearance) ?? true);
        return ResourceLabel(
          title: named ? title : appearance.kind,
          named: named,
          detail: switch (element.detail) {
            final key? => childScope.line(key).value,
            null => null,
          },
        );
      }(),
    };
  }
}

/// Adds the application's member interaction, or keyboard and pointer
/// activation through the open callback when none is installed.
Widget _wrapResourceItem(
  BuildContext context,
  PortableResourcesView view,
  PortableResourceMember member,
  Widget child,
) {
  final item =
      PortableResourcesInteractionScope.maybeOf(context)
          ?.itemBuilder(context, view, member, child) ??
      _DefaultResourceItem(view: view, member: member, child: child);
  return Rises(child: item);
}

/// Focusable member that opens on tap or activation and publishes its hover,
/// focus and routed state to the item presentation.
class _DefaultResourceItem extends HookWidget {
  const _DefaultResourceItem({
    required this.view,
    required this.member,
    required this.child,
  });

  final PortableResourcesView view;
  final PortableResourceMember member;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hovered = useState(false);
    final focused = useState(false);
    final open = view.scope.openResource;
    void activate() => open?.call(member.resource);
    return Semantics(
      button: open != null,
      label: member.appearance.name,
      child: FocusableActionDetector(
        enabled: open != null,
        mouseCursor: open == null
            ? MouseCursor.defer
            : SystemMouseCursors.click,
        onShowHoverHighlight: (value) => hovered.value = value,
        onShowFocusHighlight: (value) => focused.value = value,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              activate();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: open == null ? null : activate,
          child: PresentationInteractionScope(
            value: PresentationInteraction(
              hovered: hovered.value,
              focused: focused.value,
              routed: member.resource == view.scope.routedResource,
              disabled: !view.scope.enabled,
              readOnly: view.scope.readOnly,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _EmptyResources extends StatelessWidget {
  const _EmptyResources();

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.all(context.spacing.space3),
    child: Text(
      "Nothing here yet",
      style: context.theme.textTheme.bodySmall?.copyWith(
        color: context.colors.contentDisabled,
      ),
    ),
  );
}

/// Says what a canvas or a timeline is for while it has nothing on it.
class _EmptyPlane extends StatelessWidget {
  const _EmptyPlane({required this.hint});

  /// How a person begins, null when they cannot.
  final String? hint;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.all(context.spacing.space6),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: context.spacing.space2,
        children: [
          Text(
            "Nothing here yet",
            textAlign: TextAlign.center,
            style: context.theme.textTheme.titleMedium,
          ),
          if (hint case final hint?)
            Text(
              hint,
              textAlign: TextAlign.center,
              style: context.theme.textTheme.bodyMedium?.copyWith(
                color: context.colors.contentSecondary,
              ),
            ),
        ],
      ),
    ),
  );
}

/// Members as rows in link or order key order.
class _ResourceList extends StatelessWidget {
  const _ResourceList({required this.view, required this.element});

  final PortableResourcesView view;
  final skir.ResourcesElement element;

  @override
  Widget build(BuildContext context) {
    if (view.members.isEmpty) return const _EmptyResources();
    final dragged = PortableResourcesInteractionScope.maybeOf(context)
        ?.draggedMember;
    final rows = [
      for (final member in view.members)
        (
          key: ValueKey(member.resource) as Key,
          child: _memberPart(view, member),
        ),
    ];
    return _inOrder(
      context,
      view.members,
      SortableRows<Object>(
        rows: rows,
        onMove: _moveIn(view, element),
        dragged: dragged == null
            ? null
            : (data) => switch (_draggedOf(view, dragged(data))) {
                (:final from, :final pointer) => (row: from, pointer: pointer),
                null => null,
              },
      ),
    );
  }
}

/// How [brought] stand to each other on a graph. What has no place on one yet
/// gets the smallest there is, as the Realm gives it.
GraphArrivals? _landing(PortableResourcesHost host, PortableArrivals brought) {
  if (brought.resources.isEmpty) return null;
  GraphIdentifier idOf(skir.ResourceId id) => GraphIdentifier(id.value);
  return GraphArrivals(
    held: idOf(brought.resources.first),
    grip: brought.grip,
    carrying: {for (final id in brought.carrying) idOf(id)},
    cards: {
      for (final id in brought.resources)
        idOf(id): switch (host.graphPlacementOf(id)) {
          final at? => GraphGridRect(
            x: at.x,
            y: at.y,
            width: at.width,
            height: at.height,
          ),
          null => GraphGridRect(x: 0, y: 0, width: 1, height: 1),
        },
    },
  );
}

/// Which member of [view] is [dragged], or null when it is not one of them.
({int from, Offset pointer})? _draggedOf(
  PortableResourcesView view,
  ({skir.ResourceId resource, Offset pointer})? dragged,
) {
  if (dragged == null) return null;
  final from = view.members.indexWhere(
    (member) => member.resource == dragged.resource,
  );
  return from < 0 ? null : (from: from, pointer: dragged.pointer);
}

/// Moves a member of [view] to another place in its list, or null while that
/// is not possible.
///
/// A move needs a one to one correspondence between what shows and the items of
/// the list. A projection, sort or missing link must never change precedence.
void Function(int from, int to)? _moveIn(
  PortableResourcesView view,
  skir.ResourcesElement element,
) {
  final scope = view.scope;
  if (element.order != null || !scope.canExecuteAction) return null;
  final value = scope.read(element.control.binding)?.authoredPayload;
  if (value is! skir.DataValue_listValueWrapper) return null;
  final items = value.value.items.toList();
  if (items.length != view.members.length || items.length < 2) return null;
  for (final (index, member) in view.members.indexed) {
    final last = member.occurrence.id.location.path.segments.lastOrNull;
    if (last != skir.PathSegment.createItem(id: items[index].id)) return null;
  }
  return (from, to) {
    final others = [...items]..removeAt(from);
    scope.moveListItem(
      element.control.binding,
      items[from].id,
      to == 0 ? null : others[to - 1].id,
    );
  };
}

/// One group of a tree layout: members whose hierarchy path equals [path]
/// directly, and nested groups below it.
final class _ResourceTreeGroup {
  _ResourceTreeGroup(this.path, this.name);

  final String path;
  final String name;
  final children = <String, _ResourceTreeGroup>{};
  final members = <PortableResourceMember>[];

  /// Members of this group and every nested group.
  Iterable<PortableResourceMember> get allMembers sync* {
    yield* members;
    for (final child in children.values) {
      yield* child.allMembers;
    }
  }
}

/// Members grouped by a hierarchy path field. Each group header renders the
/// declared group node with the group bound as a hierarchy group value.
/// Expansion belongs to this widget and survives document updates.
class _ResourceTree extends HookWidget {
  const _ResourceTree({required this.layout, required this.view});

  final skir.TreeResourcesLayout layout;
  final PortableResourcesView view;

  @override
  Widget build(BuildContext context) {
    final toggled = useState(<String>{});
    final root = _ResourceTreeGroup("", "");
    for (final member in view.members) {
      final path =
          member.resourceProjection.value
              .editorValueAt(layout.path)
              ?.authoredPayload
              .authoredString ??
          "";
      var group = root;
      final segments = path.split(".").where((part) => part.isNotEmpty);
      var prefix = "";
      for (final segment in segments) {
        prefix = prefix.isEmpty ? segment : "$prefix.$segment";
        group = group.children.putIfAbsent(
          segment,
          () => _ResourceTreeGroup(prefix, segment),
        );
      }
      group.members.add(member);
    }
    bool expanded(String path) =>
        layout.initiallyExpanded != toggled.value.contains(path);
    void toggle(String path) {
      final next = {...toggled.value};
      if (!next.remove(path)) next.add(path);
      toggled.value = next;
    }

    final rows = <Widget>[];
    final shown = <PortableResourceMember>[];
    void addGroup(_ResourceTreeGroup group, int depth) {
      final children = group.children.values.toList()
        ..sort((left, right) => left.name.compareTo(right.name));
      for (final child in children) {
        final open = expanded(child.path);
        rows.add(
          KeyedSubtree(
            key: ValueKey("group:${child.path}"),
            child: _ResourceTreeGroupHeader(
              layout: layout,
              view: view,
              group: child,
              depth: depth,
              expanded: open,
              onToggle: () => toggle(child.path),
            ),
          ),
        );
        if (open) addGroup(child, depth + 1);
      }
      for (final member in group.members) {
        shown.add(member);
        rows.add(
          KeyedSubtree(
            key: ValueKey(member.resource),
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                // A sidebar keeps the names in line. Elsewhere the button that
                // folds a group stands before its name.
                start:
                    (view.scope.role == skir.PresentationRole.navigator
                        ? depth
                        : depth + 1) *
                    _treeIndent,
              ),
              child: _memberPart(view, member),
            ),
          ),
        );
      }
    }

    addGroup(root, 0);
    if (rows.isEmpty) return const _EmptyResources();
    return _inOrder(
      context,
      shown,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: rows,
      ),
    );
  }
}

const _treeIndent = 16.0;

class _ResourceTreeGroupHeader extends StatelessWidget {
  const _ResourceTreeGroupHeader({
    required this.layout,
    required this.view,
    required this.group,
    required this.depth,
    required this.expanded,
    required this.onToggle,
  });

  final skir.TreeResourcesLayout layout;
  final PortableResourcesView view;
  final _ResourceTreeGroup group;
  final int depth;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final scope = view.scope;
    final node = layout.group;
    final header = node == null
        ? Text(group.name, overflow: TextOverflow.ellipsis)
        : PortablePresentationNodeRenderer(
            node: node,
            scope: scope.declare(
              layout.groupBinding,
              _hierarchyGroupValue(scope.catalog, group),
            ),
          );
    if (scope.role == skir.PresentationRole.navigator) {
      return _interactive(context, _navigation(context));
    }
    final row = Padding(
      padding: EdgeInsetsDirectional.only(start: depth * _treeIndent),
      child: Row(
        children: [
          Button.icon(
            label: expanded ? "Collapse ${group.name}" : "Expand ${group.name}",
            icon: Icon(expanded ? Icons.expand_more : Icons.chevron_right),
            size: ButtonSize.small,
            onPressed: onToggle,
          ),
          Expanded(child: header),
        ],
      ),
    );
    return _interactive(context, row);
  }

  Widget _interactive(BuildContext context, Widget row) =>
      PortableResourcesInteractionScope.maybeOf(context)?.groupBuilder?.call(
        context,
        view,
        PortableResourcesGroup(
          field: layout.path,
          path: group.path,
          name: group.name,
          members: group.allMembers.toList(growable: false),
        ),
        row,
      ) ??
      row;

  /// A line of the sidebar that opens and closes as a whole. Of the declared
  /// group only its buttons show, as quiet icons, since a sidebar is read and
  /// not worked in.
  Widget _navigation(BuildContext context) {
    final node = layout.group;
    final scope = view.scope.declare(
      layout.groupBinding,
      _hierarchyGroupValue(view.scope.catalog, group),
    );
    return Padding(
      padding: EdgeInsetsDirectional.only(start: depth * _treeIndent),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              expanded: expanded,
              child: NavigationRow(
                icon: AnimatedRotation(
                  turns: expanded ? 0.25 : 0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: const Icon(Icons.chevron_right_rounded),
                ),
                label: group.name,
                onPressed: onToggle,
              ),
            ),
          ),
          if (node != null)
            for (final button in _buttonsIn(node))
              PortablePresentationNodeRenderer(
                node: _asIcon(button),
                scope: scope,
              ),
        ],
      ),
    );
  }

  static Iterable<skir.PresentationNode> _buttonsIn(
    skir.PresentationNode node,
  ) sync* {
    if (node.element
        case skir.PresentationElement_buttonWrapper() ||
            skir.PresentationElement_iconButtonWrapper()) {
      yield node;
      return;
    }
    for (final child in node.presentationBodyNodes) {
      yield* _buttonsIn(child);
    }
  }

  static skir.PresentationNode _asIcon(skir.PresentationNode node) =>
      switch (node.element) {
        skir.PresentationElement_buttonWrapper(:final value) =>
          (node.toMutable()
                ..element = skir.PresentationElement.createIconButton(
                  icon: skir.ExpressionNode.wrapLiteral(
                    skir.DataValue.wrapStringValue(MaterialSymbols.add_rounded),
                  ),
                  semanticLabel: value.label,
                  action: value.action,
                  appearance: null,
                  consequence: value.consequence,
                ))
              .toFrozen(),
        _ => node,
      };
}

/// The hierarchy group value a tree group header binds, typed by the catalog's
/// published hierarchy group fields.
skir.DataValue _hierarchyGroupValue(
  CheckedEditorCatalog? catalog,
  _ResourceTreeGroup group,
) {
  final types = {
    for (final field
        in catalog?.fields(selectionOfUse(hierarchyGroupUse)) ??
            const <AppliedEditorField>[])
      field.template.key: field.type,
  };
  skir.DataValue typed(String field, skir.DataValue payload) =>
      switch (types[field]) {
        skir.TypeUse_namedWrapper(:final value) => skir.DataValue.createNamed(
          actualType: value,
          payload: payload,
        ),
        _ => payload,
      };
  return skir.DataValue.createNamed(
    actualType: hierarchyGroupUse,
    payload: skir.DataValue.createRecord(
      fields: [
        skir.FieldValue(
          name: "path",
          value: typed("path", skir.DataValue.wrapStringValue(group.path)),
        ),
        skir.FieldValue(
          name: "name",
          value: skir.DataValue.wrapStringValue(group.name),
        ),
        skir.FieldValue(
          name: "members",
          value: typed(
            "members",
            skir.DataValue.createListValue(
              items: [
                for (final member in group.members)
                  skir.ListItem(
                    id: skir.ItemId(value: member.resource.value),
                    value: member.resource.toExpressionValue(),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Orders evaluated keys as `value.compare` does, with missing keys last.
/// Keys without a common order throw [skir.PortableOperationFailure].
int _compareOrderKeys(skir.DataValue? left, skir.DataValue? right) {
  if (left == null || right == null) {
    return left == null ? (right == null ? 0 : 1) : -1;
  }
  return portableCompare(left, right);
}

/// The narrowest width a timeline track header lays its member out at.
const _minimumTrackItemWidth = 72.0;

void _reportResourcesWrite(
  PortablePresentationScope scope,
  PortablePresentationWriteResult result,
) {
  unawaited(_writeResources(scope, result));
}

Future<void> _writeResources(
  PortablePresentationScope scope,
  PortablePresentationWriteResult result,
) => scope.operations.run(
  key: const PortableOperationKey.status(),
  operation: () => result,
);

TimelineElement? _timelineElement(
  BuildContext context,
  PortableTimelineCueProjection cue,
  PortablePresentationScope scope,
  TimelineIdentifier? parent,
) {
  final id = TimelineIdentifier(cue.resource.value);
  final openResource = scope.openResource;
  final open = openResource == null ? null : () => openResource(cue.resource);
  final selectable = PortableResourcesInteractionScope.maybeOf(context)
      ?.selection
      ?.of(cue.resource);
  final projected = cue.resourceProjection;
  final own = scope.catalog?.selectPresentation(
    projected.configuration,
    skir.PresentationRole.item,
  );
  final WidgetBuilder? body =
      own is SelectedEditorPresentation &&
          _hasOwnItem(own, projected.configuration)
      ? (_) => PortablePresentationNodeRenderer(
          node: own.material.layout,
          scope: scope.forResourcePresentation(projected, own),
          fillAvailableSpace: true,
        )
      : null;
  final summary = scope.forResource(projected).summary;
  Widget build(BuildContext _, TimelineElementBuildData data) => TimelineCue(
    data: data,
    appearance: cue.appearance,
    summary: summary.value ?? summary.problem,
    body: body,
    selectableId: selectable,
    onOpen: open,
  );
  return switch (cue.placement) {
    PortableTimelineKeyframe(:final frame) => TimelineKeyframe(
      id: id,
      frame: frame,
      parentId: parent,
      builder: build,
    ),
    PortableTimelineSegment(:final startFrame, :final endFrame) =>
      TimelineSegment(
        id: id,
        startFrame: startFrame,
        endFrame: endFrame,
        parentId: parent,
        children: [
          for (final child in cue.children)
            if (_timelineElement(context, child, scope, id) case final value?
                when value.endFrame <= endFrame - startFrame)
              value,
        ],
        builder: build,
      ),
  };
}

TimelineStyle _resourceTimelineStyle(
  BuildContext context,
  PortablePresentationScope scope,
  skir.ResourceTimelineAppearance appearance,
) {
  final base = TimelineStyle.fallback(Theme.of(context));
  double dimension(double? value, double fallback, {bool positive = false}) {
    if (value == null) return fallback;
    if (!value.isFinite || (positive ? value <= 0 : value < 0)) {
      throw const PresentationValueFailure(
        "Timeline dimensions must be finite and within their allowed range",
      );
    }
    return value;
  }

  Color color(skir.PresentationColor? value, Color fallback) =>
      _color(context, scope, value) ?? fallback;
  final palette = base.palette;
  return TimelineStyle(
    rulerHeight: dimension(
      appearance.rulerHeight,
      base.rulerHeight,
      positive: true,
    ),
    lanes: TimelineLanes(
      height: dimension(
        appearance.laneHeight,
        base.lanes.height,
        positive: true,
      ),
      gap: dimension(appearance.laneGap, base.lanes.gap),
      padding: dimension(appearance.trackPadding, base.lanes.padding),
    ),
    headerPadding: dimension(appearance.headerPadding, base.headerPadding),
    minHeaderWidth: base.minHeaderWidth,
    maxHeaderWidth: base.maxHeaderWidth,
    minPixelsPerFrame: base.minPixelsPerFrame,
    maxPixelsPerFrame: base.maxPixelsPerFrame,
    gridMinorMinSpacing: base.gridMinorMinSpacing,
    gridMajorMinSpacing: base.gridMajorMinSpacing,
    gridTickSteps: base.gridTickSteps,
    trailingFrames: base.trailingFrames,
    minSegmentWidth: base.minSegmentWidth,
    keyframeWidth: base.keyframeWidth,
    keyframeSize: base.keyframeSize,
    edgeHandleWidth: base.edgeHandleWidth,
    palette: TimelinePalette(
      headerBackground: color(appearance.headerColor, palette.headerBackground),
      rulerBackground: color(appearance.rulerColor, palette.rulerBackground),
      trackBackground: color(appearance.trackColor, palette.trackBackground),
      trackAltBackground: color(
        appearance.alternateTrackColor,
        palette.trackAltBackground,
      ),
      gridMinor: color(appearance.gridMinorColor, palette.gridMinor),
      gridMajor: color(appearance.gridMajorColor, palette.gridMajor),
      headerDivider: palette.headerDivider,
      textMuted: color(appearance.textMutedColor, palette.textMuted),
    ),
  );
}
