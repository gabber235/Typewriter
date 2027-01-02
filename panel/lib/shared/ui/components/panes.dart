import "package:typewriter_panel/typewriter_panel.dart";

class _PaneRegistration {
  _PaneRegistration({required this.scope});

  final FocusScopeNode scope;
  late int sequence;
  String id = "";
  bool enabled = true;
  bool primary = false;
  bool routeCurrent = true;
  _RenderPaneGeometry? renderObject;
  _PaneCoordinator? coordinator;

  Rect? readGlobalBounds() {
    final object = renderObject;
    if (object == null || !object.attached || !object.hasSize) return null;
    final rect = MatrixUtils.transformRect(
      object.getTransformTo(null),
      object.paintBounds,
    );
    if (!rect.left.isFinite ||
        !rect.top.isFinite ||
        !rect.right.isFinite ||
        !rect.bottom.isFinite ||
        rect.width <= 0 ||
        rect.height <= 0) {
      return null;
    }
    return rect;
  }
}

/// A pane's focus scope, which Tab in the enclosing scope enters only while
/// the pane holds something Tab can reach.
///
/// Tab enters a nested scope only by stopping on the scope node itself, which
/// then hands focus to its first traversable child, so the scope must stay
/// traversable. A pane without such content is skipped instead, so Tab never
/// stops on an empty pane.
class _PaneScopeNode extends FocusScopeNode {
  _PaneScopeNode({super.debugLabel});

  @override
  bool get skipTraversal => super.skipTraversal || traversalDescendants.isEmpty;
}

class _PaneSnapshot {
  const _PaneSnapshot(this.registration, this.bounds);
  final _PaneRegistration registration;
  final Rect bounds;
}

/// Coordinates focus movement between visible panes in the panel shell.
///
/// A Pane registers its focus scope and rendered bounds with the nearest
/// GlobalPaneNavigator. Directional shortcuts are evaluated after layout,
/// using the pane bounds rather than the bounds of an individual child. The
/// primary pane supplies the initial virtual origin, while the last active
/// pane supplies the fallback origin when focus is temporarily absent.
class _PaneCoordinator extends ChangeNotifier {
  final LinkedHashSet<_PaneRegistration> _registrations =
      LinkedHashSet<_PaneRegistration>.identity();
  final List<AxisDirection> _pendingDirections = [];
  _PaneRegistration? _lastActive;
  bool _disposed = false;
  bool _navigationScheduled = false;
  bool _notificationScheduled = false;
  int _eligibleCount = 0;
  int _nextSequence = 0;

  int get eligibleCount => _eligibleCount;

  void register(_PaneRegistration pane) {
    if (!_registrations.add(pane)) return;
    pane
      ..sequence = _nextSequence++
      ..coordinator = this;
    scheduleNotification();
  }

  void unregister(_PaneRegistration pane) {
    if (!_registrations.remove(pane)) return;
    if (identical(pane.coordinator, this)) pane.coordinator = null;
    if (identical(_lastActive, pane)) _lastActive = null;
    scheduleNotification();
  }

  void paneUpdated(_PaneRegistration pane) {
    if (_registrations.contains(pane)) scheduleNotification();
  }

  void markActive(_PaneRegistration pane) {
    if (_registrations.contains(pane)) _lastActive = pane;
  }

  void scheduleNotification() {
    if (_disposed || _notificationScheduled) return;
    _notificationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      _notificationScheduled = false;
      _eligibleCount = _snapshotEligiblePanes().length;
      if (hasListeners) notifyListeners();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void queueNavigation(AxisDirection direction) {
    if (_disposed) return;
    _pendingDirections.add(direction);
    if (_navigationScheduled) return;
    _navigationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed) return;
      _navigationScheduled = false;
      _processPendingNavigation();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _processPendingNavigation() {
    final directions = List<AxisDirection>.of(_pendingDirections);
    _pendingDirections.clear();
    for (final direction in directions) {
      final panes = _snapshotEligiblePanes();
      assert(
        panes.where((pane) => pane.registration.primary).length <= 1,
        "Only one eligible Pane may be primary.",
      );
      final source = _origin(panes);
      if (source == null) continue;
      final target = _nearestCandidate(source, panes, direction);
      if (target == null) continue;

      _lastActive = target.registration;
      target.registration.scope.requestFocus();
    }
    if (_pendingDirections.isNotEmpty && !_navigationScheduled) {
      queueNavigation(_pendingDirections.removeAt(0));
    }
  }

  List<_PaneSnapshot> _snapshotEligiblePanes() => _registrations
      .where(
        (pane) =>
            pane.enabled &&
            pane.routeCurrent &&
            // Not on something that leaves, such as the page before this one.
            pane.scope.canRequestFocus,
      )
      .map((pane) {
        final bounds = pane.readGlobalBounds();
        return bounds == null ? null : _PaneSnapshot(pane, bounds);
      })
      .whereType<_PaneSnapshot>()
      .toList();

  _PaneSnapshot? _origin(List<_PaneSnapshot> panes) {
    for (final pane in panes) {
      if (pane.registration.scope.hasFocus) return pane;
    }
    for (final pane in panes) {
      if (identical(pane.registration, _lastActive)) return pane;
    }
    final primaries = panes.where((pane) => pane.registration.primary).toList();
    return primaries.isEmpty ? null : primaries.first;
  }

  @override
  void dispose() {
    _disposed = true;
    _pendingDirections.clear();
    _registrations.clear();
    super.dispose();
  }
}

_PaneSnapshot? _nearestCandidate(
  _PaneSnapshot source,
  Iterable<_PaneSnapshot> panes,
  AxisDirection direction,
) {
  _PaneSnapshot? best;
  var bestDistance = double.infinity;
  for (final candidate in panes) {
    if (identical(candidate.registration, source.registration) ||
        !_isInDirection(source.bounds, candidate.bounds, direction)) {
      continue;
    }
    final distance = _distanceSquared(source.bounds, candidate.bounds);
    if (distance < bestDistance ||
        (distance == bestDistance &&
            candidate.registration.sequence < best!.registration.sequence)) {
      best = candidate;
      bestDistance = distance;
    }
  }
  return best;
}

bool _isInDirection(Rect source, Rect candidate, AxisDirection direction) {
  final displacement = _edgeDisplacement(source, candidate);
  return switch (direction) {
    AxisDirection.left =>
      displacement.dx < 0 && -displacement.dx >= displacement.dy.abs(),
    AxisDirection.right =>
      displacement.dx > 0 && displacement.dx >= displacement.dy.abs(),
    AxisDirection.up =>
      displacement.dy < 0 && -displacement.dy >= displacement.dx.abs(),
    AxisDirection.down =>
      displacement.dy > 0 && displacement.dy >= displacement.dx.abs(),
  };
}

double _distanceSquared(Rect a, Rect b) =>
    _edgeDisplacement(a, b).distanceSquared;

Offset _edgeDisplacement(Rect source, Rect candidate) {
  final dx = candidate.right < source.left
      ? candidate.right - source.left
      : candidate.left > source.right
      ? candidate.left - source.right
      : 0.0;
  final dy = candidate.bottom < source.top
      ? candidate.bottom - source.top
      : candidate.top > source.bottom
      ? candidate.top - source.bottom
      : 0.0;
  return Offset(dx, dy);
}

class _PaneCoordinatorScope extends InheritedWidget {
  const _PaneCoordinatorScope({
    required this.coordinator,
    required super.child,
  });
  final _PaneCoordinator coordinator;

  @override
  bool updateShouldNotify(_PaneCoordinatorScope oldWidget) =>
      coordinator != oldWidget.coordinator;
}

/// The page on the sheet of the panel, beside which the inspector opens.
///
/// It lies equally far from every edge, so the ring around it is whole.
class PagePane extends StatelessWidget {
  const PagePane({
    required this.id,
    required this.child,
    this.fills = false,
    super.key,
  });

  final String id;
  final Widget child;

  /// Whether the page runs on to the edge of the sheet, as a canvas does. What
  /// has to stay clear of that edge keeps the [PageRoom].
  final bool fills;

  /// The room that a page keeps free along the edge of the sheet.
  static EdgeInsets roomOf(BuildContext context) =>
      EdgeInsets.all(context.spacing.space2 + Pane.ringSize);

  @override
  Widget build(BuildContext context) {
    final margin = context.spacing.space2;
    final pane = Pane(
      id: id,
      primary: true,
      borderRadius: context.shapes.largeBorderRadius,
      margin: EdgeInsets.all(margin),
      fills: fills,
      // A page lies inside of the ring, so it turns the corner along with it.
      child: ClipRRect(
        clipBehavior: fills ? Clip.none : Clip.antiAlias,
        borderRadius: BorderRadius.all(
          context.shapes.largeRadius - const Radius.circular(Pane.ringSize),
        ),
        child: PageRoom(
          room: fills ? roomOf(context) : EdgeInsets.zero,
          child: child,
        ),
      ),
    );
    final cover = PageCover.maybeOf(context);
    if (cover == null) return pane;
    // Only a page that runs on to the edge can run on under the cover. Of any
    // other the end would be out of reach.
    return fills
        ? PageCover(
            height: max(0, cover.height - margin),
            comes: cover.comes,
            child: pane,
          )
        : AnimatedBuilder(
            animation: cover.comes,
            child: PageCover(
              height: 0,
              comes: kAlwaysCompleteAnimation,
              child: pane,
            ),
            builder: (context, child) => Padding(
              padding: EdgeInsets.only(
                bottom: cover.height * cover.comes.value,
              ),
              child: child,
            ),
          );
  }
}

/// What comes over the bottom of a page for a while, such as the bar of a
/// replay. The page keeps its place and its size, so nothing a person reads
/// moves. What floats at the bottom [StaysAbove] it.
class PageCover extends InheritedWidget {
  const PageCover({
    required this.height,
    required this.comes,
    required super.child,
    super.key,
  });

  /// How much of the page it covers once it is there.
  final double height;

  /// How much of it is there, from 0 to 1.
  final Animation<double> comes;

  static PageCover? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageCover>();

  static double heightOf(BuildContext context) => maybeOf(context)?.height ?? 0;

  @override
  bool updateShouldNotify(PageCover oldWidget) =>
      height != oldWidget.height || comes != oldWidget.comes;
}

/// Moves what floats at the bottom of a page out of the way of a [PageCover].
class StaysAbove extends StatelessWidget {
  const StaysAbove({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => switch (PageCover.maybeOf(context)) {
    PageCover(:final height, :final comes) => AnimatedBuilder(
      animation: comes,
      child: child,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, -height * comes.value),
        child: child,
      ),
    ),
    null => child,
  };
}

/// How far what floats on a page, such as its main action, has to come in from
/// the edges of a page that runs on to the edge of the sheet.
class PageRoom extends InheritedWidget {
  const PageRoom({required this.room, required super.child, super.key});

  final EdgeInsets room;

  static EdgeInsets of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageRoom>()?.room ??
      EdgeInsets.zero;

  @override
  bool updateShouldNotify(PageRoom oldWidget) => room != oldWidget.room;
}

/// Gives a region its own focus scope and participates in shell navigation.
///
/// Place this widget below [GlobalPaneNavigator]. Set [primary] on the pane
/// that should receive the first directional navigation request. Set
/// [enabled] to exclude the pane from directional navigation while retaining
/// its content. [trapFocus] controls whether keyboard traversal wraps inside
/// the pane. Navigation uses the rendered region's bounds rather than the
/// bounds of an individual child.
class Pane extends StatefulWidget {
  const Pane({
    required this.id,
    required this.child,
    this.primary = false,
    this.enabled = true,
    this.highlightOnFocus = true,
    this.trapFocus = true,
    this.margin = const EdgeInsets.all(8),
    this.fills = false,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    super.key,
  });

  /// How thick the ring is that shows where the keyboard is.
  static const ringSize = 2.0;

  final String id;
  final Widget child;
  final bool primary;
  final bool enabled;
  final bool highlightOnFocus;
  final bool trapFocus;
  final EdgeInsetsGeometry? margin;

  /// Whether the content goes on to the edge without a [margin], with the ring
  /// along that edge.
  final bool fills;
  final BorderRadiusGeometry? borderRadius;

  @override
  State<Pane> createState() => _PaneState();
}

class _PaneState extends State<Pane> {
  late final _PaneScopeNode _scope;
  late final _PaneRegistration _registration;
  _PaneCoordinator? _coordinator;
  FocusType _focusType = FocusType.none;

  @override
  void initState() {
    super.initState();
    _scope = _PaneScopeNode(debugLabel: "Pane-${widget.id}");
    _registration = _PaneRegistration(scope: _scope);
    FocusManager.instance.addListener(_focusMoved);
  }

  // Moving into a popup stays inside the pane, so its own focus never changes.
  void _focusMoved() {
    final type = FocusHighlighting.primaryAndChild(_scope);
    if (mounted && type != _focusType) setState(() => _focusType = type);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final coordinator = context
        .dependOnInheritedWidgetOfExactType<_PaneCoordinatorScope>()
        ?.coordinator;
    assert(
      coordinator != null,
      "Pane must be placed below GlobalPaneNavigator.",
    );
    if (!identical(coordinator, _coordinator)) {
      _coordinator?.unregister(_registration);
      _coordinator = coordinator;
      coordinator?.register(_registration);
    }
    _updateRegistration();
  }

  @override
  void didUpdateWidget(Pane oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateRegistration();
  }

  void _updateRegistration() {
    _registration
      ..id = widget.id
      ..enabled = widget.enabled
      ..primary = widget.primary
      ..routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    _scope
      ..debugLabel = "Pane-${widget.id}"
      ..traversalEdgeBehavior = widget.trapFocus
          ? TraversalEdgeBehavior.closedLoop
          : TraversalEdgeBehavior.parentScope
      ..directionalTraversalEdgeBehavior = TraversalEdgeBehavior.stop;
    _coordinator?.paneUpdated(_registration);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusMoved);
    _coordinator?.unregister(_registration);
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget result = FocusScope(
      node: _scope,
      // Explicit, since the widget otherwise copies the node's computed
      // skipTraversal back into it and an empty first frame would stick.
      skipTraversal: false,
      onFocusChange: (focused) {
        if (focused) _coordinator?.markActive(_registration);
      },
      child: widget.child,
    );
    Widget ring(Widget child) => FocusHighlight(
      type: _focusType,
      borderRadius: widget.borderRadius,
      size: widget.enabled ? Pane.ringSize : 0,
      child: child,
    );
    if (widget.fills) {
      return Stack(
        fit: StackFit.passthrough,
        children: [
          _PaneGeometryMarker(registration: _registration, child: result),
          if (widget.highlightOnFocus)
            Positioned.fill(
              child: IgnorePointer(child: ring(const SizedBox.expand())),
            ),
        ],
      );
    }
    if (widget.highlightOnFocus) {
      result = ring(result);
    } else if (widget.borderRadius != null) {
      result = DecoratedBox(
        decoration: BoxDecoration(borderRadius: widget.borderRadius),
        child: result,
      );
    }
    result = _PaneGeometryMarker(registration: _registration, child: result);
    if (widget.margin != null) {
      result = Padding(padding: widget.margin!, child: result);
    }
    return result;
  }
}

class _PaneGeometryMarker extends SingleChildRenderObjectWidget {
  const _PaneGeometryMarker({required this.registration, required super.child});
  final _PaneRegistration registration;

  @override
  _RenderPaneGeometry createRenderObject(BuildContext context) =>
      _RenderPaneGeometry(registration);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPaneGeometry renderObject,
  ) {
    renderObject.registration = registration;
  }
}

class _RenderPaneGeometry extends RenderProxyBox {
  _RenderPaneGeometry(this._registration);
  _PaneRegistration _registration;
  Size? _previousSize;

  _PaneRegistration get registration => _registration;

  set registration(_PaneRegistration value) {
    if (identical(value, _registration)) return;
    if (identical(_registration.renderObject, this)) {
      _registration.renderObject = null;
    }
    _registration = value;
    if (attached) {
      _registration.renderObject = this;
      _registration.coordinator?.scheduleNotification();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _registration.renderObject = this;
    _registration.coordinator?.scheduleNotification();
  }

  @override
  void performLayout() {
    super.performLayout();
    if (_previousSize == size) return;
    _previousSize = size;
    _registration.coordinator?.scheduleNotification();
  }

  @override
  void detach() {
    if (identical(_registration.renderObject, this)) {
      _registration.renderObject = null;
      _registration.coordinator?.scheduleNotification();
    }
    _previousSize = null;
    super.detach();
  }
}

/// Provides the coordinator and shortcuts used by descendant [Pane] widgets.
///
/// Navigation is enabled only when at least two eligible panes are laid out.
/// Requests are deferred until after the current frame so route transitions,
/// registration changes, and geometry changes are observed together.
class GlobalPaneNavigator extends StatefulWidget {
  const GlobalPaneNavigator({required this.child, super.key});
  final Widget child;

  @override
  State<GlobalPaneNavigator> createState() => _GlobalPaneNavigatorState();
}

class _GlobalPaneNavigatorState extends State<GlobalPaneNavigator> {
  late final _PaneCoordinator _coordinator;

  @override
  void initState() {
    super.initState();
    _coordinator = _PaneCoordinator()..addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _coordinator
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  /// The same ones each time. Panes move on every frame of one that slides, and
  /// new shortcuts would build all that shows them again.
  late final _switching = [
    ActionShortcut.direction(
      command: NavigationCommands.switchPane,
      priority: -10,
      show: false,
      onDirection: (_, direction) =>
          _coordinator.queueNavigation(switch (direction) {
            TraversalDirection.up => AxisDirection.up,
            TraversalDirection.down => AxisDirection.down,
            TraversalDirection.left => AxisDirection.left,
            TraversalDirection.right => AxisDirection.right,
          }),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final shortcuts = _coordinator.eligibleCount > 1
        ? _switching
        : const <ActionShortcut>[];
    return _PaneCoordinatorScope(
      coordinator: _coordinator,
      child: RegisteredActionShortcuts(
        shortcuts: shortcuts,
        child: ActionSet(shortcuts: shortcuts, child: widget.child),
      ),
    );
  }
}
