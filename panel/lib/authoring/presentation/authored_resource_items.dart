import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Installs authored resource interactions at the portable resources
/// boundary: selection and opening for every layout, one [ResourceDrag] from
/// every member, and drop targets on members, tree group headers, graph
/// canvases and link field controls.
class AuthoredResourcesInteractions extends StatelessWidget {
  const AuthoredResourcesInteractions({
    required this.authoringScope,
    required this.binding,
    required this.child,
    this.prepareValue,
    super.key,
  });

  final AuthoringScope authoringScope;
  final RealmEditingBinding? binding;
  final Future<skir.PreparedValue> Function(skir.ValuePreparationRequest)?
  prepareValue;
  final Widget child;

  @override
  Widget build(BuildContext context) => PortableResourcesInteractionScope(
    layoutBuilder: (context, view, layout) => _AuthoredResourcesLayout(
      authoringScope: authoringScope,
      binding: binding,
      view: view,
      prepareValue: prepareValue,
      child: layout,
    ),
    selectableFor: (resource) =>
        AuthoringResourceIdentifier.inScope(authoringScope, resource),
    itemBuilder: (context, view, member, content) {
      final resources = _AuthoredResourcesScope.of(context);
      if (resources == null) return content;
      final identifier = AuthoringResourceIdentifier.inScope(
        authoringScope,
        member.resource,
      );
      return switch (view.layout) {
        PortableResourcesLayoutKind.graph => AuthoredGraphItem(
          identifier: identifier,
          resources: resources,
          child: content,
        ),
        _ when view.scope.role == skir.PresentationRole.navigator =>
          AuthoredNavigatorItem(
            identifier: identifier,
            resources: resources,
            label: member.appearance.name,
            child: content,
          ),
        PortableResourcesLayoutKind.grid => AuthoredResourceItem(
          identifier: identifier,
          resources: resources,
          child: Column(
            children: [
              Expanded(child: content),
              ResourceFacts(scope: authoringScope, resource: member.resource),
            ],
          ),
        ),
        _ => AuthoredResourceItem(
          identifier: identifier,
          resources: resources,
          child: content,
        ),
      };
    },
    groupBuilder: (context, view, group, header) {
      final resources = _AuthoredResourcesScope.of(context);
      if (resources == null) return header;
      return AuthoredResourceGroupHeader(
        resources: resources,
        group: group,
        child: header,
      );
    },
    orderBuilder: (context, view, rows, onMove) =>
        SortableRows<GraphDragPayload<ResourceDrag>>(
          rows: rows,
          onMove: onMove,
          dragged: (payload) {
            final drag = payload.value;
            final pointer = payload.pointer;
            if (pointer == null || drag.subjects.length > 1) return null;
            final row = view.members.indexWhere(
              (member) => member.resource == drag.primary.resourceId,
            );
            return row < 0 ? null : (row: row, pointer: pointer);
          },
        ),
    canvasBuilder: (context, view, toGrid, canvas) {
      final resources = _AuthoredResourcesScope.of(context);
      final location = view.location;
      if (resources == null || location == null) return canvas;
      return ResourceDropTarget(
        scope: authoringScope,
        canMutate: resources.canMutate,
        // A foreign resource is linked into the field and placed at the
        // pointer; a resource owned elsewhere moves to the canvas owner.
        destinations: (pointer) {
          final anchor = toGrid(pointer);
          return [
            DropDestination.linkField(location, anchor: anchor),
            DropDestination.resource(location.resource, anchor: anchor),
          ];
        },
        builder: (context, hover) =>
            ResourceDropHighlight(hover: hover, child: canvas),
      );
    },
    graphCompanion: (context, view, edges) =>
        _AuthoredResourcesScope.graphOf(context)?.call(edges),
    linkFieldBuilder: (context, location, control) {
      final bound = binding;
      // Only the bound resource's own link fields take drops; a reference
      // preview of another resource nested in this editor leaves them to the
      // targets around it.
      if (bound == null || location.resource != bound.resource) return control;
      return ResourceDropTarget.at(
        scope: authoringScope,
        destination: DropDestination.linkField(location),
        canMutate: () => !bound.blocked,
        builder: (context, hover) =>
            ResourceDropHighlight(hover: hover, child: control),
      );
    },
    child: child,
  );
}

class _AuthoredResourcesLayout extends ConsumerStatefulWidget {
  const _AuthoredResourcesLayout({
    required this.authoringScope,
    required this.binding,
    required this.view,
    required this.child,
    this.prepareValue,
  });

  final AuthoringScope authoringScope;
  final RealmEditingBinding? binding;
  final PortableResourcesView view;
  final Future<skir.PreparedValue> Function(skir.ValuePreparationRequest)?
  prepareValue;
  final Widget child;

  @override
  ConsumerState<_AuthoredResourcesLayout> createState() =>
      _AuthoredResourcesLayoutState();
}

class _AuthoredResourcesLayoutState
    extends ConsumerState<_AuthoredResourcesLayout> {
  PortablePresentationScope get _scope => widget.view.scope;

  bool get canMutate =>
      mounted &&
      _scope.enabled &&
      !_scope.readOnly &&
      widget.binding != null &&
      !widget.binding!.blocked;

  @override
  Widget build(BuildContext context) {
    final expectedBinding = widget.binding;
    final expectedResource = _scope.resource;
    final expectedScope = widget.authoringScope;
    final resources = AuthoredResourcesContext(
      authoringScope: widget.authoringScope,
      binding: widget.binding,
      scope: _scope,
      prepareValue: widget.prepareValue,
      canMutate: () =>
          canMutate &&
          identical(widget.binding, expectedBinding) &&
          _scope.resource == expectedResource &&
          widget.authoringScope == expectedScope,
    );
    final page = _scope.resource;
    final onCanvas = widget.view.layout == PortableResourcesLayoutKind.graph;
    final run = page != null && onCanvas
        ? ref.watch(pageRunProvider(widget.authoringScope, page))
        : null;
    final problems = onCanvas
        ? ref.watch(realmProblemsProvider(widget.authoringScope))
        : const RealmProblems();
    return _AuthoredResourcesScope(
      resources: resources,
      run: run,
      graph: (edges) => PortableGraphCompanion(
        linking: switch (widget.view.location) {
          final location? when resources.canMutate() => AuthoredGraphLinking(
            ref: ref,
            scope: widget.authoringScope,
            page: location,
            members: {
              for (final member in widget.view.members) member.resource,
            },
            edges: {for (final edge in edges) edge.id: edge},
            canMutate: resources.canMutate,
          ),
          _ => null,
        },
        trail: run?.trail(edges),
        problems: problems.of,
      ),
      child: ResourceOperationSurface(
        canMutate: resources.canMutate,
        child: RegisteredActionShortcuts(
          shortcuts: [
            // Read only content keeps the key from deleting what is around it.
            if (!canMutate)
              ActionShortcut(
                command: ItemCommands.delete,
                priority: 0,
                onInvoke: (_) {},
              ),
          ],
          child: SelectionOperationShortcuts(child: widget.child),
        ),
      ),
    );
  }
}

class _AuthoredResourcesScope extends InheritedWidget {
  const _AuthoredResourcesScope({
    required this.resources,
    required this.graph,
    required super.child,
    this.run,
  });
  final AuthoredResourcesContext resources;
  final PortableGraphCompanion Function(List<PortableResourceEdge> edges) graph;
  final PageRun? run;

  static AuthoredResourcesContext? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_AuthoredResourcesScope>()
      ?.resources;

  static PortableGraphCompanion Function(List<PortableResourceEdge> edges)?
  graphOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_AuthoredResourcesScope>()
      ?.graph;

  static PageRun? runOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_AuthoredResourcesScope>()
      ?.run;

  @override
  bool updateShouldNotify(_AuthoredResourcesScope oldWidget) =>
      resources != oldWidget.resources || run != oldWidget.run;
}

/// One resources layout and the commands shared by its input paths.
class AuthoredResourcesContext {
  const AuthoredResourcesContext({
    required this.authoringScope,
    required this.binding,
    required this.scope,
    required this.canMutate,
    this.prepareValue,
  });

  final AuthoringScope authoringScope;
  final RealmEditingBinding? binding;
  final PortablePresentationScope scope;
  final bool Function() canMutate;
  final Future<skir.PreparedValue> Function(skir.ValuePreparationRequest)?
  prepareValue;

  bool isRouted(AuthoringResourceIdentifier identifier) =>
      identifier.resourceId == scope.routedResource;

  void open(AuthoringResourceIdentifier identifier) =>
      scope.openResource?.call(identifier.resourceId);
}

/// Drag and drop for one member: it drags itself, with the selection when it
/// is selected, and receives drops onto itself. [builder] styles the member
/// for the drop hover; an accepted hover also shows its hint.
class _ResourceItemDragAndDrop extends ConsumerWidget {
  const _ResourceItemDragAndDrop({
    required this.identifier,
    required this.resources,
    required this.builder,
    this.feedback,
    this.region = false,
    this.behind = false,
    this.still = false,
  });

  final AuthoringResourceIdentifier identifier;
  final AuthoredResourcesContext resources;
  final Widget Function(BuildContext context, ResourceDropHover hover) builder;
  final WidgetBuilder? feedback;

  /// Marks the target as a graph node region, so the graph's own move target
  /// leaves drops onto this node to it.
  final bool region;

  /// Whether it lies behind the others, so what is dropped on it goes to the
  /// graph it lies on.
  final bool behind;

  /// Whether a drag on it is meant for what is inside, such as selecting words.
  final bool still;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final drag = ResourceDrag.forSelection(
      primary: identifier,
      selection: ref.watch(selectionProvider),
    );
    final target = behind
        ? builder(context, ResourceDropHover.idle)
        : ResourceDropTarget.at(
            scope: resources.authoringScope,
            destination: DropDestination.resource(identifier.resourceId),
            canMutate: resources.canMutate,
            builder: (context, hover) => Semantics(
              label: hover.accepted ? hover.hint : null,
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  builder(context, hover),
                  if (hover.hint case final hint? when hover.accepted)
                    PositionedDirectional(
                      bottom: 0,
                      end: 0,
                      child: IgnorePointer(child: DropHintChip(hint: hint)),
                    ),
                ],
              ),
            ),
          );
    return ResourceDragSource(
      drag: drag,
      enabled: !still && resources.canMutate(),
      feedback: feedback,
      child: region && !behind
          ? GraphDragTargetRegion(targetId: identifier.graphId, child: target)
          : target,
    );
  }
}

/// A member of a workspace layout: selected by tap or activation; double tap
/// opens it, like the Open operation.
class AuthoredResourceItem extends HookConsumerWidget {
  const AuthoredResourceItem({
    required this.identifier,
    required this.resources,
    required this.child,
    super.key,
  });

  final AuthoringResourceIdentifier identifier;
  final AuthoredResourcesContext resources;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = useFocusNode();
    return Selector(
      selectableId: identifier,
      focusNode: focus,
      onDoubleTap: () => openAuthoredResource(ref, identifier),
      builder: (selected, focused, hovered) => _ResourceItemDragAndDrop(
        identifier: identifier,
        resources: resources,
        builder: (context, hover) => PresentationInteractionScope(
          value: PresentationInteraction(
            selected: selected,
            focused: focused,
            hovered: hovered,
            routed: resources.isRouted(identifier),
            disabled: !resources.scope.enabled,
            readOnly: !resources.canMutate(),
            dropAccepted: hover.accepted,
            dropRejected: hover.rejected,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// A member of a navigator: tap or activation opens it, like a sidebar link.
class AuthoredNavigatorItem extends HookWidget {
  const AuthoredNavigatorItem({
    required this.identifier,
    required this.resources,
    required this.label,
    required this.child,
    super.key,
  });

  final AuthoringResourceIdentifier identifier;
  final AuthoredResourcesContext resources;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hovered = useState(false);
    final focused = useState(false);
    final routed = resources.isRouted(identifier);
    // The label names the whole row; the member's own text would repeat it.
    // Excluding that text also drops the gesture detector's tap action, so
    // the row offers its own.
    return Semantics(
      button: true,
      selected: routed,
      label: label,
      onTap: () => resources.open(identifier),
      excludeSemantics: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (value) => hovered.value = value,
        onShowFocusHighlight: (value) => focused.value = value,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              resources.open(identifier);
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => resources.open(identifier),
          child: _ResourceItemDragAndDrop(
            identifier: identifier,
            resources: resources,
            builder: (context, hover) => PresentationInteractionScope(
              value: PresentationInteraction(
                hovered: hovered.value,
                focused: focused.value,
                routed: routed,
                disabled: !resources.scope.enabled,
                dropAccepted: hover.accepted,
                dropRejected: hover.rejected,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// A graph member: selection, portable visual state, repositioning through
/// the graph and drops onto the node.
class AuthoredGraphItem extends HookConsumerWidget {
  const AuthoredGraphItem({
    required this.identifier,
    required this.resources,
    required this.child,
    super.key,
  });

  final AuthoringResourceIdentifier identifier;
  final AuthoredResourcesContext resources;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = useFocusNode();
    final editable = resources.canMutate();
    final scope = resources.authoringScope;
    final resource = identifier.resourceId;
    final (:behind, :inPlace) = ref.watch(
      workingAuthoringDocumentProvider(scope).select((document) {
        final type = document.value?.resource(resource)?.configuration;
        final catalog = document.value?.catalog;
        return (
          behind: type != null && catalog!.carries(type),
          inPlace: type != null && catalog!.isWrittenInPlace(type),
        );
      }),
    );
    final written = editable && inPlace;
    final writing =
        written &&
        ref.watch(writingInPlaceProvider(scope).select((it) => it == resource));
    void write() {
      ref.read(selectionProvider.notifier).selectAll([identifier]);
      ref.read(writingInPlaceProvider(scope).notifier).start(resource);
    }

    // What is inside starts over when the item is selected.
    return PressedTwice(
      onPressedTwice: written && !writing ? write : null,
      child: LayoutBuilder(
        builder: (context, constraints) => Selector(
          selectableId: identifier,
          focusNode: focus,
          onActivate: written ? write : null,
          builder: (selected, focused, hovered) {
            Widget content(ResourceDropHover hover) =>
                PresentationInteractionScope(
                  value: PresentationInteraction(
                    selected: selected,
                    focused: focused,
                    hovered: hovered,
                    routed: resources.isRouted(identifier),
                    disabled: !resources.scope.enabled,
                    readOnly: !editable,
                    writing: writing,
                    dropAccepted: hover.accepted,
                    dropRejected: hover.rejected,
                  ),
                  child: child,
                );
            return _ResourceItemDragAndDrop(
              identifier: identifier,
              resources: resources,
              region: true,
              behind: behind,
              still: writing,
              builder: (context, hover) => Semantics(
                selected: selected,
                child: RunStepLayer(
                  step: _AuthoredResourcesScope.runOf(context)
                      ?.of(identifier.resourceId),
                  child: written
                      ? InPlaceWriter(
                          writing: writing,
                          item: focus,
                          onFinished: () => ref
                              .read(writingInPlaceProvider(scope).notifier)
                              .finish(resource),
                          child: content(hover),
                        )
                      : content(hover),
                ),
              ),
              feedback: (context) => PortableDiagnosticPreview(
                operations: resources.scope.operations,
                child: Material(
                  type: MaterialType.transparency,
                  child: SizedBox(
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    child: content(ResourceDropHover.idle),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A tree group header: dragging it carries every member below it, and a
/// drop moves the dragged resources into this group. Moving members between
/// groups by keyboard is an edit of their grouped field.
class AuthoredResourceGroupHeader extends ConsumerWidget {
  const AuthoredResourceGroupHeader({
    required this.resources,
    required this.group,
    required this.child,
    super.key,
  });

  final AuthoredResourcesContext resources;
  final PortableResourcesGroup group;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final target = ResourceDropTarget.at(
      scope: resources.authoringScope,
      destination: DropDestination.regroup(group.field, group.path),
      canMutate: resources.canMutate,
      builder: (context, hover) =>
          ResourceDropHighlight(hover: hover, child: child),
    );
    final first = group.members.firstOrNull;
    if (first == null) return target;
    final primary = AuthoringResourceIdentifier.inScope(
      resources.authoringScope,
      first.resource,
    );
    return ResourceDragSource(
      drag: ResourceDrag(
        scope: resources.authoringScope,
        primary: primary,
        subjects: [for (final member in group.members) member.resource],
        group: DraggedGroup(field: group.field, path: group.path),
      ),
      enabled: resources.canMutate(),
      feedback: (context) => ResourceDragFeedback(
        label: group.name,
        accent: Theme.of(context).colorScheme.primary,
        count: group.members.length,
      ),
      child: target,
    );
  }
}
