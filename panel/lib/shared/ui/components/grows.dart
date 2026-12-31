import "package:typewriter_panel/typewriter_panel.dart";

/// How everything opens that lies on top of the page: it grows out of what
/// opened it, and goes back there.
///
/// A menu, a popup, a dialog and the search all use it. The far edge of a large
/// one goes no further than that of a small one, so a window full of changes
/// opens as calmly as a menu. Nothing is laid out or painted again for it, and
/// it can be used while it still grows.
class Grows extends StatelessWidget {
  const Grows({
    required this.presence,
    required this.from,
    required this.child,
    super.key,
  });

  static const comes = Duration(milliseconds: 220);
  static const goes = Duration(milliseconds: 120);

  /// It is solid halfway, so what it covers and what it shows are only mixed for
  /// a moment.
  static final _solid = CurveTween(
    curve: const Interval(0, 0.5, curve: Curves.easeOut),
  );

  /// The clock for one of these. It waits for a large [child] to be built, so
  /// the start of the motion is never lost.
  static AnimationController clock(TickerProvider vsync) => AnimationController(
    vsync: SteadyTickers(vsync),
    duration: comes,
    reverseDuration: goes,
  );

  /// Where [context] is in the window.
  static Rect? placeOf(BuildContext context) =>
      switch (context.mounted ? context.findRenderObject() : null) {
        final RenderBox box when box.attached && box.hasSize =>
          MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          ),
        _ => null,
      };

  /// How much of it is there, from 0 to 1.
  final Animation<double> presence;

  /// Where in the window the thing is that opened it. Without one it grows from
  /// its own middle.
  final Rect? Function() from;
  final Widget child;

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: presence.drive(_solid),
    // It is there from the first frame, however faint.
    alwaysIncludeSemantics: true,
    child: _Growing(
      presence: presence,
      from: from,
      still: MediaQuery.disableAnimationsOf(context),
      child: RepaintBoundary(child: OutOfLight(child: child)),
    ),
  );
}

class _Growing extends SingleChildRenderObjectWidget {
  const _Growing({
    required this.presence,
    required this.from,
    required this.still,
    required super.child,
  });

  final Animation<double> presence;
  final Rect? Function() from;
  final bool still;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGrowing(presence, from, still);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderGrowing)
        ..presence = presence
        ..from = from
        ..still = still;
}

class _RenderGrowing extends RenderProxyBox {
  _RenderGrowing(this._presence, this.from, this._still);

  /// How far its furthest edge comes, and how small a small one starts.
  static const _way = 32.0;
  static const _smallest = 0.88;

  Rect? Function() from;

  Animation<double> _presence;
  Animation<double> get presence => _presence;
  set presence(Animation<double> value) {
    if (_presence == value) return;
    if (attached) {
      _presence.removeListener(_moved);
      value.addListener(_moved);
    }
    _presence = value;
    _moved();
  }

  bool _still;
  bool get still => _still;
  set still(bool value) {
    if (_still == value) return;
    _still = value;
    _moved();
  }

  bool _grows = false;

  void _moved() {
    final grows = !_still && _presence.value < 1;
    if (!grows && !_grows) return;
    if (grows != _grows) {
      _grows = grows;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsCompositedLayerUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _presence.addListener(_moved);
    _moved();
  }

  @override
  void detach() {
    _presence.removeListener(_moved);
    super.detach();
  }

  @override
  bool get isRepaintBoundary => _grows;

  /// The point that stays where it is: the one closest to what opened it.
  Offset get _root {
    final own = Offset.zero & size;
    final opener = from();
    if (opener == null) return own.center;
    final toHere = Matrix4.tryInvert(getTransformTo(null));
    if (toHere == null) return own.center;
    final center = MatrixUtils.transformPoint(toHere, opener.center);
    return Offset(
      clampDouble(center.dx, own.left, own.right),
      clampDouble(center.dy, own.top, own.bottom),
    );
  }

  @override
  OffsetLayer updateCompositedLayer({
    required covariant TransformLayer? oldLayer,
  }) {
    final start = max(_smallest, 1 - _way / max(1, size.longestSide));
    final scale = lerpDouble(
      start,
      1,
      Curves.easeOutCubic.transform(_presence.value),
    )!;
    final root = _root;
    return (oldLayer ?? TransformLayer())
      ..transform = (Matrix4.identity()
        ..translateByDouble(root.dx, root.dy, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1)
        ..translateByDouble(-root.dx, -root.dy, 0, 1));
  }
}

/// A route on top of the page whose content [Grows] out of what opened it.
class GrowingRoute<T> extends PopupRoute<T> {
  GrowingRoute({
    required this.builder,
    required this.from,
    this.barrierColor,
    this.barrierLabel,
    this.barrierDismissible = true,
  }) : super(traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop);

  final WidgetBuilder builder;

  bool _away = false;

  /// Whether it is out of sight for good, and lets everything through to the
  /// page.
  bool get isAway => _away;

  /// Takes it out of sight while something that was dragged from it goes on
  /// over the page. Closing it now would end that drag, so whoever calls this
  /// calls [close] once the drag is over.
  void stepAway() {
    if (_away) return;
    setState(() => _away = true);
    changedInternalState();
    unawaited(controller!.reverse());
  }

  void close() {
    if (isActive) navigator!.removeRoute(this);
  }

  @override
  Widget buildModalBarrier() =>
      IgnorePointer(ignoring: _away, child: super.buildModalBarrier());

  /// Where the opener was, which may be gone when this closes.
  final Rect? from;

  @override
  final Color? barrierColor;

  @override
  final String? barrierLabel;

  @override
  final bool barrierDismissible;

  @override
  Duration get transitionDuration => Grows.comes;

  @override
  Duration get reverseTransitionDuration => Grows.goes;

  @override
  AnimationController createAnimationController() => Grows.clock(navigator!);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: Builder(builder: builder),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => IgnorePointer(
    ignoring: _away,
    child: Grows(presence: animation, from: () => from, child: child),
  );
}
