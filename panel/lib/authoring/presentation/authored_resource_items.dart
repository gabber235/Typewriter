import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Installs authored resource interactions at the portable resources
/// boundary: selection and opening for every layout, one [ResourceDrag] from
/// every member, and drop targets on members, tree group headers, graph
/// canvases and link field controls.
class AuthoredResourcesInteractions extends HookConsumerWidget {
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
  Widget build(BuildContext context, WidgetRef ref) {
    final centers = ref.watch(canvasCentersProvider);
    final selected = useSelected(ref);
    // An edit builds this again, and what it offers stays the same then.
    return useMemoized(() => _interactions(centers, selected), [
      authoringScope,
      binding,
      prepareValue,
      centers,
      selected,
    ]).around(child);
  }

  PortableResourcesInteractionScope _interactions(
    CanvasCenters centers,
    ValueListenable<List<SelectableIdentifier>> selected,
  ) => PortableResourcesInteractionScope(
    onGraphCentered: _reportingTo(centers),
    layoutBuilder: (context, view, layout) => _AuthoredResourcesLayout(
      authoringScope: authoringScope,
      binding: binding,
      view: view,
      prepareValue: prepareValue,
      child: layout,
    ),
    selection: PortableResourcesSelection(
      selected: selected,
      of: (resource) =>
          AuthoringResourceIdentifier.inScope(authoringScope, resource),
      onBoxed: (context, resources) =>
          ProviderScope.containerOf(
            context,
            listen: false,
          ).read(selectionProvider.notifier).takeBox([
            for (final resource in resources)
              AuthoringResourceIdentifier.inScope(authoringScope, resource),
          ]),
    ),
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
          lifts: true,
          child: ShapeMark(
            mark: ResourceProblemMark(
              scope: authoringScope,
              resource: member.resource,
            ),
            child: content,
          ),
        ),
        _ => AuthoredResourceItem(
          identifier: identifier,
          resources: resources,
          // A row of a timeline begins with the card of its track.
          lifts: view.layout == PortableResourcesLayoutKind.timeline,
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
    draggedMember: (payload) => switch (payload) {
      GraphDragPayload<ResourceDrag>(
        :final value,
        :final canHover,
        pointer: final pointer?,
      )
          when canHover &&
              value.scope == authoringScope &&
              value.subjects.length == 1 =>
        (resource: value.primary.resourceId, pointer: pointer),
      _ => null,
    },
    arrivals: (context, view) {
      final container = ProviderScope.containerOf(context, listen: false);
      final drag = container.read(resourceInHandProvider);
      if (drag == null ||
          !drag.canHover ||
          drag.value.scope != authoringScope ||
          drag.value.group != null) {
        return null;
      }
      final there = {for (final member in view.members) member.resource};
      final taken = {drag.value.primary.resourceId, ...drag.value.subjects};
      final document = container
          .read(workingAuthoringDocumentProvider(authoringScope))
          .value;
      final resources = [
        for (final id in document?.withLoad(taken) ?? taken)
          if (!there.contains(id)) id,
      ];
      return resources.isEmpty
          ? null
          : PortableArrivals(
              resources: resources,
              carrying: {
                for (final id in resources)
                  if (document?.resource(id) case final record?
                      when document!.catalog.carries(record.configuration))
                    id,
              },
              grip: drag.grip,
            );
    },
    canvasBuilder: (context, view, ground, canvas) {
      final resources = _AuthoredResourcesScope.of(context);
      final location = view.location;
      if (resources == null || location == null) return canvas;
      return ResourceDropTarget(
        scope: authoringScope,
        canMutate: resources.canMutate,
        ground: true,
        // A foreign resource is linked into the field and placed at the
        // pointer; a resource owned elsewhere moves to the canvas owner.
        destinations: (pointer) {
          final anchor = ground.landingAt(pointer);
          return [
            DropDestination.linkField(location, anchor: anchor),
            DropDestination.resource(location.resource, anchor: anchor),
          ];
        },
        builder: (context, hover) =>
            _LandingGround(ground: ground, hover: hover, child: canvas),
      );
    },
    graphCompanion: (context, view, edges) =>
        _AuthoredResourcesScope.graphOf(context)?.call(edges),
    edgeBuilder: (context, view, edge) =>
        AuthoredGraphLink(scope: authoringScope, location: edge.link),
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
    child: const SizedBox.shrink(),
  );

  /// The canvas also reports when it leaves, too late to read a provider.
  static void Function(PortableResourcesView view, Offset? center) _reportingTo(
    CanvasCenters centers,
  ) => (view, center) {
    if (view.location?.resource case final owner?) {
      centers.report(owner, center);
    }
  };
}

/// A plane that shows where a drop lands, so it only has to say when nothing
/// can.
class _LandingGround extends HookWidget {
  const _LandingGround({
    required this.ground,
    required this.hover,
    required this.child,
  });

  final GraphGround ground;
  final ResourceDropHover hover;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    useEffect(() {
      // What is on the plane is being built now.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) ground.takes.value = hover.accepted;
      });
      return null;
    }, [ground.takes, hover.accepted]);
    return ResourceDropHighlight(
      hover: hover.accepted ? ResourceDropHover.idle : hover,
      child: Semantics(label: hover.accepted ? hover.hint : null, child: child),
    );
  }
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
  AuthoredResourcesContext? _resources;
  bool Function()? _mutates;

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
    final before = _resources;
    final resources = _resources = AuthoredResourcesContext(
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
    // What can be done with the selection follows this, so it only is another
    // one when its answer can be.
    final mutates = _mutates = before == resources
        ? _mutates ?? resources.canMutate
        : resources.canMutate;
    final page = _scope.resource;
    final onCanvas = widget.view.layout == PortableResourcesLayoutKind.graph;
    final onTimeline =
        widget.view.layout == PortableResourcesLayoutKind.timeline;
    // It changes with every step of a player, so only what shows it listens.
    final xray = page != null && (onCanvas || onTimeline)
        ? pageXRayProvider(widget.authoringScope, page)
        : null;
    final problems = onCanvas
        ? ref.watch(realmProblemsProvider(widget.authoringScope))
        : const RealmProblems();
    return _AuthoredResourcesScope(
      resources: resources,
      xray: xray,
      nameOf: _nameOf,
      problems: problems,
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
        lights: xray == null
            ? null
            : (graph) => Consumer(
                builder: (context, ref, _) {
                  final seen = ref.watch(xray);
                  return graph(
                    seen?.trail(edges),
                    seen == null
                        ? null
                        : (context, member) => _noteOf(seen, member),
                  );
                },
              ),
        problems: problems.of,
      ),
      child: ResourceOperationSurface(
        canMutate: mutates,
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
          child: SelectionOperationShortcuts(
            child: switch (xray) {
              final xray? => Consumer(
                child: widget.child,
                builder: (context, ref, child) {
                  final seen = ref.watch(xray);
                  return XRayKeyed(
                    // The bar of a replay takes its place.
                    xray: onCanvas && seen?.replay == null ? seen : null,
                    onClear: () =>
                        clearPageXRay(ref, widget.authoringScope, page!),
                    child: TimelinePlays(
                      playhead: seen?.playhead,
                      child: child!,
                    ),
                  );
                },
              ),
              null => widget.child,
            },
          ),
        ),
      ),
    );
  }

  /// What a resource of the realm is called, on this page or elsewhere.
  String? _nameOf(skir.ResourceId resource) =>
      widget.view.members
          .firstWhereOrNull((it) => it.resource == resource)
          ?.appearance
          .name ??
      ref
          .read(resourceAppearanceProvider(widget.authoringScope, resource))
          ?.name;

  Widget? _noteOf(PageXRay xray, skir.ResourceId member) {
    final state = xray.states[member];
    final visits = xray.visitsOf(member);
    if (!XRayNote.speaks(state, visits)) return null;
    final relations = ref
        .read(workingAuthoringDocumentProvider(widget.authoringScope))
        .value
        ?.relations;
    return XRayNote(
      state: state,
      visits: visits,
      nameOf: _nameOf,
      pageOf: (entry) => switch (relations?.ownerOf(entry)) {
        final page? => _nameOf(page),
        null => null,
      },
      onGo: (entry) => _scope.openResource?.call(entry),
      onClear: _clear,
      onReplay: (trigger) => ref
          .read(xRayReplayingProvider(widget.authoringScope).notifier)
          .open(trigger, still: MediaQuery.disableAnimationsOf(context)),
    );
  }

  void _clear(Iterable<XRayTrigger> triggers) {
    final player = ref.read(chosenPlayerProvider(widget.authoringScope));
    if (player == null) return;
    ref
        .read(
          xRayMemoriesProvider(widget.authoringScope, player.player).notifier,
        )
        .clear(triggers);
  }
}

class _AuthoredResourcesScope extends InheritedWidget {
  const _AuthoredResourcesScope({
    required this.resources,
    required this.graph,
    required super.child,
    required this.nameOf,
    required this.problems,
    this.xray,
  });
  final AuthoredResourcesContext resources;
  final String? Function(skir.ResourceId resource) nameOf;
  final RealmProblems problems;
  final PortableGraphCompanion Function(List<PortableResourceEdge> edges) graph;
  final PageXRayProvider? xray;

  static AuthoredResourcesContext? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_AuthoredResourcesScope>()
      ?.resources;

  static PortableGraphCompanion Function(List<PortableResourceEdge> edges)?
  graphOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_AuthoredResourcesScope>()
      ?.graph;

  /// [child] with what the X-ray tells about the entry [id].
  static Widget seen(
    BuildContext context,
    skir.ResourceId id, {
    required Widget child,
  }) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_AuthoredResourcesScope>();
    if (scope == null) return child;
    return Consumer(
      child: child,
      builder: (context, ref, child) => XRayLayer(
        scope: scope.resources.authoringScope,
        xray: switch (scope.xray) {
          final xray? => ref.watch(xray),
          null => null,
        },
        entry: id,
        nameOf: scope.nameOf,
        problems: scope.problems.of[id] ?? const [],
        child: child!,
      ),
    );
  }

  @override
  bool updateShouldNotify(_AuthoredResourcesScope oldWidget) =>
      resources != oldWidget.resources ||
      xray != oldWidget.xray ||
      problems != oldWidget.problems;
}

/// One resources layout and the commands shared by its input paths. An edit
/// makes a new one, which is the same for as long as it offers the same.
@immutable
class AuthoredResourcesContext {
  AuthoredResourcesContext({
    required this.authoringScope,
    required this.binding,
    required this.scope,
    required this.canMutate,
    this.prepareValue,
  }) : _couldMutate = canMutate();

  final AuthoringScope authoringScope;
  final RealmEditingBinding? binding;
  final PortablePresentationScope scope;
  final bool Function() canMutate;
  final bool _couldMutate;
  final Future<skir.PreparedValue> Function(skir.ValuePreparationRequest)?
  prepareValue;

  @override
  bool operator ==(Object other) =>
      other is AuthoredResourcesContext &&
      other.authoringScope == authoringScope &&
      other.binding == binding &&
      other.prepareValue == prepareValue &&
      other._couldMutate == _couldMutate &&
      other.scope.resource == scope.resource &&
      other.scope.routedResource == scope.routedResource &&
      other.scope.enabled == scope.enabled &&
      identical(other.scope.operations, scope.operations);

  @override
  int get hashCode => Object.hash(authoringScope, scope.resource, _couldMutate);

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
    this.look,
    this.region = false,
    this.behind = false,
    this.still = false,
  });

  final AuthoringResourceIdentifier identifier;
  final AuthoredResourcesContext resources;
  final Widget Function(BuildContext context, ResourceDropHover hover) builder;

  /// Draws the member while a person holds it.
  final Widget? look;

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
                  if (hover.ownHint case final hint?)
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
      look: switch (look) {
        final look? => (_, size) => LiftedCard(
          size: size,
          count: drag.subjects.length,
          child: PortableDiagnosticPreview(
            // As it was when a person took it. The page may be gone by now.
            operations: AlwaysStoppedAnimation(
              resources.scope.operations.value,
            ),
            child: look,
          ),
        ),
        null => null,
      },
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
    this.lifts = false,
    super.key,
  });

  final AuthoringResourceIdentifier identifier;
  final AuthoredResourcesContext resources;
  final Widget child;

  /// Whether a drag takes it along as it is, as a card. A row is too wide for
  /// that, and only its name follows the pointer.
  final bool lifts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focus = useFocusNode();
    return Selector(
      selectableId: identifier,
      focusNode: focus,
      onDoubleTap: () => openAuthoredResource(ref, identifier),
      builder: (selected, focused, hovered) {
        Widget content(ResourceDropHover hover, {bool lifted = false}) =>
            PresentationInteractionScope(
              value: PresentationInteraction(
                selected: selected && !lifted,
                focused: focused && !lifted,
                hovered: hovered || lifted,
                routed: resources.isRouted(identifier),
                disabled: !resources.scope.enabled,
                readOnly: !resources.canMutate(),
                dropAccepted: hover.accepted,
                dropRejected: hover.rejected,
              ),
              child: child,
            );
        return _ResourceItemDragAndDrop(
          identifier: identifier,
          resources: resources,
          builder: (context, hover) => content(hover),
          look: lifts ? content(ResourceDropHover.idle, lifted: true) : null,
        );
      },
    );
  }
}

/// A card that follows the pointer at its full size. Several that go along
/// show how many there are.
class LiftedCard extends StatelessWidget {
  const LiftedCard({
    required this.size,
    required this.count,
    required this.child,
    super.key,
  });

  final Size size;
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: SizedBox.fromSize(
      size: size,
      child: Stack(
        children: [
          Positioned.fill(child: child),
          if (count > 1)
            PositionedDirectional(
              top: context.spacing.space2,
              end: context.spacing.space2,
              child: ResourceDragCount(count),
            ),
        ],
      ),
    ),
  );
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

    return PressedTwice(
      onPressedTwice: written && !writing ? write : null,
      child: Selector(
        selectableId: identifier,
        focusNode: focus,
        onActivate: written ? write : null,
        builder: (selected, focused, hovered) {
          Widget content(ResourceDropHover hover, {bool writing = false}) =>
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
              child: _AuthoredResourcesScope.seen(
                context,
                resource,
                child: written
                    ? InPlaceWriter(
                        writing: writing,
                        item: focus,
                        onFinished: () => ref
                            .read(writingInPlaceProvider(scope).notifier)
                            .finish(resource),
                        child: content(hover, writing: writing),
                      )
                    : content(hover),
              ),
            ),
            look: _AuthoredResourcesScope.seen(
              context,
              resource,
              child: ShapeShadow(child: content(ResourceDropHover.idle)),
            ),
          );
        },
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
      standIn: ResourceDragFeedback(
        label: group.name,
        accent: Theme.of(context).colorScheme.primary,
        count: group.members.length,
      ),
      child: target,
    );
  }
}
