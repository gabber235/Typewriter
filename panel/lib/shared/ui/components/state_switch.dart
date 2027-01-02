import "package:typewriter_panel/typewriter_panel.dart";

/// A cover that says there is something to wait for. Another place inside of it
/// that waits as well simply goes on with it.
abstract interface class WaitingCover {}

/// A cover whose parts come and go on their own, see [Arriving]. The front of
/// light of a [StateSwitch] takes only its shapes, which it wraps in a
/// [CoverShapes].
abstract interface class ArrivesInParts {}

/// A cover with other shapes than what comes after it, so its content arrives
/// by itself instead of turning out of those shapes.
abstract interface class CoversWithOtherShapes {}

/// One place that loads, shows its content, turns out empty or fails, and
/// carries each of these into the next.
///
/// [content] is the real thing, and [cover] is what stands there instead of it:
/// a [Shimmer], a [StandIn] or an [ErrorScreen]. A front of
/// light turns one into the other in place, so nothing moves that a person
/// already reads. What it shows first is simply there.
///
/// Content below a cover keeps its state. It can be used as soon as the cover
/// is gone from here, also while the last of the cover still leaves. Every
/// change can turn around on its way.
///
/// `SliverStateSwitch` does the same between slivers. An [AsyncValue] makes
/// either of them by itself.
class StateSwitch extends _StateSwitch {
  const StateSwitch({required super.content, required super.cover, super.key});

  @override
  State<StateSwitch> createState() => _BoxSwitchState();
}

/// A [StateSwitch] in a scroll view. Its [content] is a sliver, and its [cover]
/// is a box that fills what is left of the view.
class SliverStateSwitch extends _StateSwitch {
  const SliverStateSwitch({
    required super.content,
    required super.cover,
    super.key,
  });

  @override
  State<SliverStateSwitch> createState() => _SliverSwitchState();
}

abstract class _StateSwitch extends StatefulWidget {
  const _StateSwitch({required this.content, required this.cover, super.key});

  final Widget? content;
  final Widget? cover;
}

/// One thing a switch shows, for as long as any of it stands.
class _Layer {
  _Layer({
    required this.owner,
    required this.widget,
    required this.isCover,
    required TickerProvider vsync,
    required bool stands,
    this.shapesBefore,
  }) : presence = AnimationController(
         vsync: vsync,
         duration: takes,
         value: stands ? 1 : 0,
       );

  /// Short enough that nobody waits for it, and long enough to follow.
  static const takes = Duration(milliseconds: 520);
  static const takesReduced = Duration(milliseconds: 140);

  final key = UniqueKey();
  final _SwitchState owner;
  final bool isCover;
  final AnimationController presence;
  Widget widget;
  LightSide side = LightSide.behind;
  bool leaving = false;

  /// Whether it takes the place of its own shapes, so nothing in it may move.
  bool inPlace = false;

  /// How visible the shapes of this layer are right now.
  double Function()? shapes;

  /// How visible the shapes were that this layer takes the place of, so a
  /// [Shimmer] in here goes on with them instead of starting from nothing.
  final double? shapesBefore;

  void arrive() {
    if (!leaving && (presence.isAnimating || presence.value == 1)) return;
    leaving = false;
    // The front that takes something away also brings it back when it turns.
    if (presence.value == 0) side = LightSide.behind;
    unawaited(presence.forward());
  }

  void leave() {
    if (leaving) return;
    leaving = true;
    if (presence.value == 1) side = LightSide.ahead;
    unawaited(presence.reverse());
  }
}

abstract class _SwitchState<W extends _StateSwitch> extends State<W>
    with TickerProviderStateMixin {
  _Layer? _content;
  final _covers = <_Layer>[];
  final _light = LightPlace();
  LayerScope? _outer;

  late final _steady = SteadyTickers(this);

  _Layer? get _cover => _covers.where((layer) => !layer.leaving).firstOrNull;

  /// What stands here now, or arrives.
  _Layer? get _shown =>
      _cover ??
      switch (_content) {
        final content? when !content.leaving => content,
        _ => null,
      };

  Iterable<_Layer> get _layers => [?_content, ..._covers];

  /// The place itself, in the window.
  Rect? get place {
    if (!mounted) return null;
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize && box.attached
        ? MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          )
        : null;
  }

  @override
  void initState() {
    super.initState();
    if (widget.content case final content?) {
      _content = _layer(content, isCover: false, stands: widget.cover == null);
      // Content that starts below a cover comes later.
      _content!.leaving = widget.cover != null;
    }
    if (widget.cover case final cover?) {
      _covers.add(_layer(cover, isCover: true, stands: true));
    }
    if (widget.cover is WaitingCover) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _goOnWithOuterWait());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _outer = LayerScope._maybeOf(context);
    final takes = MediaQuery.disableAnimationsOf(context)
        ? _Layer.takesReduced
        : _Layer.takes;
    for (final layer in _layers) {
      layer.presence.duration = takes;
    }
  }

  /// Content that only waits further, over the whole place, is no news. It
  /// takes over from the wait before it without anyone noticing.
  void _goOnWithOuterWait() {
    final outer = _outer?._layer;
    if (outer == null || outer.isCover || !outer.presence.isAnimating) return;
    final (here, there) = (place, outer.owner.place);
    if (here == null || there == null || !here.isAbout(there)) return;
    outer.owner._finish();
  }

  void _finish() {
    for (final layer in [..._layers]) {
      layer.presence.value = layer.leaving ? 0 : 1;
    }
  }

  bool _updating = false;

  @override
  void didUpdateWidget(W oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updating = true;
    _update();
    _updating = false;
  }

  void _update() {
    final before = _shown;
    final shapes = before?.shapes?.call();
    final cover = widget.cover;

    if (widget.content case final content?) {
      if (_content case final layer?) {
        layer.widget = content;
      } else {
        _content = _layer(
          content,
          isCover: false,
          stands: before == null,
          shapes: shapes,
        );
      }
    }
    final there = widget.content != null && cover == null;
    if (!there) _content?.leave();

    _Layer? shown;
    if (cover != null) {
      shown = _covers
          .where((layer) => Widget.canUpdate(layer.widget, cover))
          .lastOrNull;
      if (shown == null) {
        shown = _layer(
          cover,
          isCover: true,
          stands: before == null,
          shapes: shapes,
        );
        _covers.add(shown);
      } else {
        shown.widget = cover;
      }
    }
    for (final layer in [..._covers]) {
      if (layer != shown) layer.leave();
    }
    shown?.arrive();
    if (there) {
      final content = _content!;
      if (content.presence.value == 0) {
        content.inPlace =
            (shapes ?? 0) > 0 && before?.widget is! CoversWithOtherShapes;
      }
      content.arrive();
    }
  }

  _Layer _layer(
    Widget widget, {
    required bool isCover,
    required bool stands,
    double? shapes,
  }) {
    late final _Layer layer;
    layer = _Layer(
      owner: this,
      widget: widget,
      isCover: isCover,
      vsync: _steady,
      stands: stands,
      shapesBefore: shapes,
    );
    if (_content ?? _covers.firstOrNull case final other?) {
      layer.presence.duration = other.presence.duration;
    }
    layer.presence.addStatusListener((status) {
      if (status.isAnimating) return;
      // One that leaves before its first frame is gone right away, which is
      // while this already builds.
      if (_updating) return _drop(layer);
      setState(() => _drop(layer));
    });
    return layer;
  }

  void _drop(_Layer layer) {
    if (!layer.leaving || layer.presence.value > 0) return;
    if (layer.isCover) {
      _covers.remove(layer);
    } else if (widget.content == null) {
      _content = null;
    } else {
      return;
    }
    // Its widgets still listen until this frame is built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      layer.presence.dispose();
    });
  }

  @override
  void dispose() {
    for (final layer in _layers) {
      layer.presence.dispose();
    }
    super.dispose();
  }

  Widget _buildCover(_Layer layer) {
    final widget = layer.widget;
    return ExcludeInteraction(
      key: layer.key,
      excluding: layer.leaving,
      child: LayerScope._(
        layer: layer,
        outer: _outer,
        child: widget is ArrivesInParts ? widget : CoverShapes(child: widget),
      ),
    );
  }

  /// The covers, of which the one that stands decides how large they are.
  Widget? _buildCovers() => _covers.isEmpty
      ? null
      : _Layers(
          shown: max(0, _covers.indexWhere((layer) => !layer.leaving)),
          children: [for (final layer in _covers) _buildCover(layer)],
        );
}

class _BoxSwitchState extends _SwitchState<StateSwitch> {
  @override
  Widget build(BuildContext context) {
    final content = _content;
    final layers = [
      if (content != null)
        ExcludeSemantics(
          key: content.key,
          excluding: content.leaving,
          child: IgnorePointer(
            ignoring: content.leaving,
            child: Offstage(
              offstage: content.leaving && content.presence.value == 0,
              child: TickerMode(
                enabled: !content.leaving || content.presence.value > 0,
                child: LightSweep(
                  presence: content.presence,
                  side: content.side,
                  inPlace: content.inPlace,
                  place: _light,
                  child: RepaintBoundary(
                    child: LayerScope._(
                      layer: content,
                      outer: _outer,
                      child: content.widget,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      for (final layer in _covers) _buildCover(layer),
    ];
    final shown = _shown;
    return _Layers(
      shown: shown == null
          ? 0
          : max(0, layers.indexWhere((widget) => widget.key == shown.key)),
      children: layers,
    );
  }
}

class _SliverSwitchState extends _SwitchState<SliverStateSwitch> {
  @override
  Rect? get place => null;

  @override
  Widget build(BuildContext context) {
    final content = _content;
    return _SliverLayers(
      covered: _cover != null,
      content: content == null
          ? null
          : SliverIgnorePointer(
              key: content.key,
              ignoring: content.leaving,
              sliver: SliverLightSweep(
                presence: content.presence,
                side: content.side,
                inPlace: content.inPlace,
                sliver: LayerScope._(
                  layer: content,
                  outer: _outer,
                  child: content.widget,
                ),
              ),
            ),
      covers: _buildCovers(),
    );
  }
}

/// Tells what is in a [StateSwitch] how it comes and goes.
class LayerScope extends InheritedWidget {
  LayerScope._({
    required this._layer,
    required LayerScope? outer,
    required super.child,
  }) : _outer = outer,
       _side = _layer.side,
       _leaving =
           _layer.leaving || (outer != null && outer.isCover && outer._leaving);

  final _Layer _layer;
  final LayerScope? _outer;
  final LightSide _side;
  final bool _leaving;

  /// Whether what is here stands in for the real thing.
  bool get isCover => _layer.isCover;

  /// Whether something else takes this place.
  bool get leaving => _leaving;

  /// Where the front of light is that brings or takes this.
  (Animation<double>, LightSide) get front => (_layer.presence, _side);

  /// The place in the window that this is in, once it is laid out.
  Rect? get place => _layer.owner.place;

  /// How visible the shapes are that this takes the place of, while it does.
  double get shapesBefore {
    final here = _layer.presence.value < 1 ? _layer.shapesBefore ?? 0.0 : 0.0;
    final outer = _outer;
    return outer == null ? here : max(here, outer.shapesBefore);
  }

  /// Tells how visible the shapes in here are, for as long as they are asked.
  void shapesAre(double Function() visible) {
    if (isCover) _layer.shapes = visible;
  }

  static LayerScope? _maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LayerScope>();

  static LayerScope? maybeOf(BuildContext context) => _maybeOf(context);

  /// The scope of the cover [context] is a part of, or null inside content.
  static LayerScope? coverOf(BuildContext context) =>
      switch (_maybeOf(context)) {
        final scope? when scope.isCover => scope,
        _ => null,
      };

  @override
  bool updateShouldNotify(LayerScope oldWidget) =>
      oldWidget._layer != _layer ||
      oldWidget._side != _side ||
      oldWidget._leaving != _leaving;
}

/// The shapes of a cover, which the front of light brings and takes.
class CoverShapes extends StatelessWidget {
  const CoverShapes({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cover = LayerScope.coverOf(context);
    final (presence, side) =
        cover?.front ?? (kAlwaysCompleteAnimation, LightSide.behind);
    return LightSweep(
      presence: presence,
      side: side,
      place: cover?._layer.owner._light,
      child: child,
    );
  }
}

/// Comes up when what it is in arrives, and goes at once when it leaves.
///
/// Parts with a higher [order] come a little later, so an eye can follow. They
/// have their place from the start, so nothing moves but themselves.
class Arriving extends HookWidget {
  const Arriving({
    required this.child,
    this.order = 0,
    this.after = Duration.zero,
    super.key,
  });

  final int order;

  /// How long ago it began to come, where it goes on with something that
  /// looks the same.
  final Duration after;
  final Widget child;

  static const _comes = Duration(milliseconds: 640);
  static const _goes = Duration(milliseconds: 180);
  static const _step = 0.11;
  static const _length = 0.45;
  static const _rise = 12.0;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final arrival = useArrival(comes: _comes, goes: _goes, after: after);
    final start = min(order * _step, 1 - _length);
    final look = still
        ? arrival
        : arrival.drive(
            CurveTween(
              curve: Interval(
                start,
                start + _length,
                curve: Curves.easeOutCubic,
              ),
            ),
          );
    return AnimatedBuilder(
      animation: look,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, still ? 0 : _rise * (1 - look.value)),
        child: child,
      ),
      child: FadeTransition(opacity: look, child: child),
    );
  }
}

/// How far a part of a cover has arrived. It turns around when the cover
/// leaves, and on a cover that comes back.
AnimationController useArrival({
  required Duration comes,
  required Duration goes,
  Duration after = Duration.zero,
}) {
  final context = useContext();
  final still = MediaQuery.disableAnimationsOf(context);
  final leaving = LayerScope.coverOf(context)?.leaving ?? false;
  final ticks = useSingleTickerProvider();
  final arrival = useMemoized(
    () => AnimationController(
      vsync: SteadyTickers(ticks),
      value: min(1, after.inMicroseconds / comes.inMicroseconds),
    ),
  );
  useEffect(() => arrival.dispose, [arrival]);
  arrival
    ..duration = still ? _Layer.takesReduced : comes
    ..reverseDuration = still ? _Layer.takesReduced : goes;
  useEffect(() {
    unawaited(leaving ? arrival.reverse() : arrival.forward());
    return null;
  }, [leaving]);
  return arrival;
}

extension on Rect {
  bool isAbout(Rect other) =>
      (topLeft - other.topLeft).distance < 1 &&
      (bottomRight - other.bottomRight).distance < 1;
}

/// Lays its children on top of each other. The [shown] one decides how large
/// the place is, and only that one is there for whoever looks for it.
class _Layers extends MultiChildRenderObjectWidget {
  const _Layers({required this.shown, required super.children});

  final int shown;

  @override
  MultiChildRenderObjectElement createElement() => _LayersElement(this);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLayers(shown);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderLayers).shown = shown;
}

class _LayersElement extends MultiChildRenderObjectElement {
  _LayersElement(_Layers super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    final shown = (widget as _Layers).shown;
    for (final (index, child) in children.indexed) {
      if (index == shown) visitor(child);
    }
  }
}

class _LayerPlace extends ContainerBoxParentData<RenderBox> {}

class _RenderLayers extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _LayerPlace>,
        RenderBoxContainerDefaultsMixin<RenderBox, _LayerPlace> {
  _RenderLayers(this._shown);

  int _shown;
  int get shown => _shown;
  set shown(int value) {
    if (_shown == value) return;
    _shown = value;
    markNeedsLayout();
  }

  RenderBox? get _current => getChildrenAsList().elementAtOrNull(_shown);

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _LayerPlace) child.parentData = _LayerPlace();
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _current?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _current?.getMaxIntrinsicWidth(height) ?? 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      _current?.getMinIntrinsicHeight(width) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _current?.getMaxIntrinsicHeight(width) ?? 0;

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _current?.getDryLayout(constraints) ?? constraints.smallest;

  @override
  double? computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) => _current?.getDryBaseline(constraints, baseline);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      _current?.getDistanceToActualBaseline(baseline);

  @override
  void performLayout() {
    final current = _current;
    for (final child in getChildrenAsList()) {
      child.layout(constraints, parentUsesSize: child == current);
    }
    size = current?.size ?? constraints.smallest;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      _current?.hitTest(result, position: position) ?? false;

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

enum _SliverSlot { content, covers }

class _SliverLayers
    extends SlottedMultiChildRenderObjectWidget<_SliverSlot, RenderObject> {
  const _SliverLayers({
    required this.covered,
    required this.content,
    required this.covers,
  });

  final bool covered;
  final Widget? content;
  final Widget? covers;

  @override
  Iterable<_SliverSlot> get slots => _SliverSlot.values;

  @override
  Widget? childForSlot(_SliverSlot slot) => switch (slot) {
    _SliverSlot.content => content,
    _SliverSlot.covers => covers,
  };

  @override
  SlottedRenderObjectElement<_SliverSlot, RenderObject> createElement() =>
      _SliverLayersElement(this);

  @override
  _RenderSliverLayers createRenderObject(BuildContext context) =>
      _RenderSliverLayers(covered: covered);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSliverLayers renderObject,
  ) => renderObject.covered = covered;
}

class _SliverLayersElement
    extends SlottedRenderObjectElement<_SliverSlot, RenderObject> {
  _SliverLayersElement(_SliverLayers super.widget);

  @override
  void debugVisitOnstageChildren(ElementVisitor visitor) {
    final shown = (widget as _SliverLayers).covered
        ? _SliverSlot.covers
        : _SliverSlot.content;
    visitChildren((child) {
      if (child.slot == shown) visitor(child);
    });
  }
}

class _RenderSliverLayers extends RenderSliver
    with
        SlottedContainerRenderObjectMixin<_SliverSlot, RenderObject>,
        RenderSliverHelpers {
  _RenderSliverLayers({required this._covered});

  /// The least height a cover gets, for a page with much above it.
  static const _least = 320.0;

  bool _covered;
  bool get covered => _covered;
  set covered(bool value) {
    if (_covered == value) return;
    _covered = value;
    markNeedsLayout();
  }

  RenderSliver? get _content =>
      childForSlot(_SliverSlot.content) as RenderSliver?;
  RenderBox? get _covers => childForSlot(_SliverSlot.covers) as RenderBox?;

  /// The one a person can use.
  RenderObject? get _current => _covered ? _covers : _content;

  @override
  void setupParentData(RenderObject child) {
    if (child.parentData is! SliverPhysicalParentData) {
      child.parentData = SliverPhysicalParentData();
    }
  }

  @override
  void performLayout() {
    final content = _content;
    final covers = _covers;
    content?.layout(constraints, parentUsesSize: true);
    var extent = 0.0;
    if (covers != null) {
      extent = max(
        _least,
        constraints.viewportMainAxisExtent - constraints.precedingScrollExtent,
      );
      covers.layout(
        constraints.asBoxConstraints(minExtent: extent, maxExtent: extent),
        parentUsesSize: true,
      );
    }
    if (!_covered) {
      geometry = content?.geometry ?? SliverGeometry.zero;
      return;
    }
    final painted = calculatePaintOffset(constraints, from: 0, to: extent);
    geometry = SliverGeometry(
      scrollExtent: extent,
      paintExtent: painted,
      cacheExtent: calculateCacheOffset(constraints, from: 0, to: extent),
      maxPaintExtent: extent,
      hitTestExtent: painted,
      hasVisualOverflow: true,
    );
  }

  Offset get _coverPlace => Offset(0, -constraints.scrollOffset);

  @override
  double childMainAxisPosition(RenderObject child) =>
      child == _covers ? -constraints.scrollOffset : 0;

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    if (child == _covers) {
      transform.translateByDouble(_coverPlace.dx, _coverPlace.dy, 0, 1);
    }
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_current case final current?) visitor(current);
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    if (!_covered) {
      return _content?.hitTest(
            result,
            mainAxisPosition: mainAxisPosition,
            crossAxisPosition: crossAxisPosition,
          ) ??
          false;
    }
    final covers = _covers;
    return covers != null &&
        hitTestBoxChild(
          BoxHitTestResult.wrap(result),
          covers,
          mainAxisPosition: mainAxisPosition,
          crossAxisPosition: crossAxisPosition,
        );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_content case final content? when content.geometry!.visible) {
      context.paintChild(content, offset);
    }
    if (_covers case final covers?) {
      context.paintChild(covers, offset + _coverPlace);
    }
  }
}
