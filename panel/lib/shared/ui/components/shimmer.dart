import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

/// Shows the shapes of [child] while what it needs is still loading.
///
/// Give it the real widget, filled with made up content. Its shapes then always
/// match what takes their place, also after someone changes that widget. A light
/// runs over all of it, and another one stays with the pointer.
///
/// The first moment shows nothing, since most things load faster than anyone
/// can look. Where shapes stood already, it goes on with those. A [StateSwitch]
/// turns it into what loaded.
class Shimmer extends HookWidget implements WaitingCover {
  const Shimmer({
    required this.label,
    required this.child,
    this.fades = false,
    super.key,
  });

  /// What is loading, for a screen reader.
  final String label;
  final Widget child;

  /// Whether it gets fainter towards the end of its place, for a list of which nobody knows
  /// yet how long it is.
  final bool fades;

  /// Whether what is built here is only read for its shapes, so it needs no
  /// pictures from the internet.
  static bool shapesOnly(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ShapesOnly>() != null;

  @override
  Widget build(BuildContext context) {
    final scope = LayerScope.maybeOf(context);
    final light = useShimmer(startsAt: () => scope?.shapesBefore ?? 0)
      ..holds = scope != null && scope.isCover && scope.leaving;
    scope?.shapesAre(() => light.presence);
    final pointer = usePointerLight();
    return pointer.follow(
      _Bones(
        look: _BoneLook(
          ink: Surface.foregroundOf(context),
          surface: Surface.colorOf(context),
          light: light,
          pointer: pointer,
          fades: fades,
          front: LayerScope.coverOf(context)?.front,
          label: "Loading $label",
          direction: Directionality.of(context),
        ),
        child: _Still(child: child),
      ),
    );
  }
}

/// The shapes of [child] at rest: what could be here, but is not. Only the
/// pointer brings light.
class Ghost extends HookWidget {
  const Ghost({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pointer = usePointerLight();
    final scope = LayerScope.coverOf(context)?..shapesAre(() => 1);
    return pointer.follow(
      _Bones(
        look: _BoneLook(
          ink: Surface.foregroundOf(context),
          surface: Surface.colorOf(context),
          pointer: pointer,
          fades: true,
          front: scope?.front,
          direction: Directionality.of(context),
        ),
        child: _Still(child: child),
      ),
    );
  }
}

/// Keeps what is only read for its shapes from moving or taking the keyboard.
class _Still extends StatelessWidget {
  const _Still({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => _ShapesOnly(
    child: MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: TickerMode(enabled: false, child: ExcludeFocus(child: child)),
    ),
  );
}

class _ShapesOnly extends InheritedWidget {
  const _ShapesOnly({required super.child});

  @override
  bool updateShouldNotify(_ShapesOnly oldWidget) => false;
}

/// Follows the light that runs over everything that is busy.
///
/// All of them follow the time of the frame, so they are always equally far.
/// [startsAt] tells how visible it is in its first frame.
ShimmerLight useShimmer({bool active = true, double Function()? startsAt}) {
  final context = useContext();
  final still = !active || MediaQuery.disableAnimationsOf(context);
  final vsync = useSingleTickerProvider();
  final light = useMemoized(ShimmerLight._)..startsAt = startsAt;
  useEffect(() => light.dispose, [light]);
  useEffect(() {
    if (still) {
      light._rest();
      return null;
    }
    light._rests = false;
    final ticker = vsync.createTicker(
      (_) => light._moveTo(SchedulerBinding.instance.currentFrameTimeStamp),
    )..start();
    return ticker.dispose;
  }, [still, light]);
  return light;
}

/// How far the light is that runs over what is busy.
final class ShimmerLight extends ChangeNotifier {
  ShimmerLight._();

  Duration? _since;
  Duration? _now;

  static const _round = Duration(milliseconds: 2100);

  /// The part of a round in which the light runs. It is away for the rest.
  static const _running = 0.78;
  static const _quiet = Duration(milliseconds: 160);
  static const _arrival = Duration(milliseconds: 260);

  /// Which way it runs: to the right and a little down.
  static final _way = Offset.fromDirection(0.32);

  /// How visible it is in its first frame.
  double Function()? startsAt;

  /// Whether it gets no more visible than it is. What loaded this fast never
  /// needed it.
  bool get holds => _held != null;
  set holds(bool holds) {
    if (this.holds == holds) return;
    final reached = presence;
    _held = holds ? reached : null;
    if (_now case final now? when !holds) _since = _sinceFor(reached, now);
  }

  double? _held;

  /// When it must have started to be this visible [now].
  static Duration _sinceFor(double presence, Duration now) =>
      presence == 0 ? now : now - _quiet - _arrival * presence;

  void _moveTo(Duration time) {
    _since ??= _sinceFor(clampDouble(startsAt?.call() ?? 0, 0, 1), time);
    _now = time;
    notifyListeners();
  }

  void _rest() {
    _rests = true;
    _since = null;
    _now = null;
  }

  /// Whether it stands still, so nothing of it comes later.
  bool _rests = false;

  /// How much of what is busy shows already.
  double get presence =>
      _held ??
      switch ((_since, _now)) {
        (final since?, final now?) => clampDouble(
          (now - since - _quiet).inMicroseconds / _arrival.inMicroseconds,
          0,
          1,
        ),
        _ => _rests ? 1 : clampDouble(startsAt?.call() ?? 0, 0, 1),
      };

  /// How far the light has to go to cross [region].
  double lengthOf(Rect region) =>
      region.width * _way.dx + region.height * _way.dy;

  static double _reachIn(double length) => clampDouble(length * 0.3, 60, 260);

  /// Where the middle of the light is on its way over [region]. It starts
  /// before the first corner and ends past the last one.
  double middleOver(Rect region) {
    final now = _now;
    final length = lengthOf(region);
    final reach = _reachIn(length);
    if (now == null) return -reach;
    final round =
        now.inMicroseconds.remainder(_round.inMicroseconds) /
        _round.inMicroseconds;
    final share = Curves.easeInOutSine.transform(min(1, round / _running));
    return lerpDouble(-reach, length + reach, share)!;
  }

  /// Where the edge of a front of light begins and ends that is [along] its way
  /// over [region], from 0 to 1. It takes the way of the light that runs here.
  static ({Offset from, Offset to}) frontOver(Rect region, double along) {
    final length = region.width * _way.dx + region.height * _way.dy;
    final reach = _reachIn(length);
    final middle = lerpDouble(-reach, length + reach, along)!;
    return (
      from: region.topLeft + _way * (middle - reach),
      to: region.topLeft + _way * (middle + reach),
    );
  }

  /// The light in [ink] over [region]. It is as strong as [rest] wherever the
  /// light is not, and [lit] in its middle. Null while there is no light.
  ui.Shader? over(
    Rect region,
    Color ink, {
    required double rest,
    required double lit,
  }) {
    if (_now == null) return null;
    final reach = _reachIn(lengthOf(region));
    final middle = middleOver(region);
    Color strong(double strength) => ink.withValues(alpha: ink.a * strength);
    final soft = strong(lerpDouble(rest, lit, 0.5)!);
    return ui.Gradient.linear(
      region.topLeft + _way * (middle - reach),
      region.topLeft + _way * (middle + reach),
      [strong(rest), soft, strong(lit), soft, strong(rest)],
      const [0, 0.28, 0.5, 0.72, 1],
    );
  }
}

@immutable
final class _BoneLook {
  _BoneLook({
    required this.ink,
    required this.surface,
    required this.direction,
    required this.fades,
    required this.pointer,
    this.light,
    this.front,
    this.label,
  });

  final Color ink;
  final Color surface;
  final TextDirection direction;
  final bool fades;
  final PointerLight pointer;
  final ShimmerLight? light;

  /// What brings or takes these shapes. They light up where it passes.
  final (Animation<double>, LightSide)? front;
  final String? label;

  /// How strong the light at the pointer is, and how far it reaches.
  static const _near = 0.42;
  static const _reach = 190.0;

  late final motion = Listenable.merge([light, pointer, front?.$1]);

  /// The part of their strength that shapes lose down to the end of the place.
  static const _faded = 0.6;

  static const _ground = 0.045;
  static const _rest = 0.1;
  static const _lit = 0.36;

  void paint(Canvas canvas, Rect region, RenderObject root) {
    final presence = light?.presence ?? 1;
    if (presence == 0 || region.isEmpty) return;
    final bones = collectBones(root, surface: surface);
    if (bones.isEmpty) return;
    final shader = light?.over(region, ink, rest: _rest, lit: _lit);
    final lit = Rect.fromCircle(center: pointer.at, radius: _reach);
    final near = pointer.strength == 0 ? null : _nearLight();
    final passing = _passing(region);
    canvas
      ..save()
      ..clipRect(region);
    for (final (:shape, :ground) in bones) {
      if (!shape.outerRect.overlaps(region)) continue;
      final strength =
          presence *
          (fades
              ? 1 -
                    _faded *
                        clampDouble(
                          (shape.center.dy - region.top) / region.height,
                          0,
                          1,
                        )
              : 1);
      final paint = Paint();
      if (ground) {
        paint.color = ink.withValues(alpha: ink.a * _ground * strength);
      } else if (shader != null) {
        paint
          ..shader = shader
          ..color = ink.withValues(alpha: strength);
      } else {
        paint.color = ink.withValues(alpha: ink.a * _rest * strength);
      }
      canvas.drawRRect(shape, paint);
      if (passing != null && !ground) {
        canvas.drawRRect(
          shape,
          Paint()
            ..shader = passing
            ..color = ink.withValues(alpha: strength),
        );
      }
      if (near == null || !shape.outerRect.overlaps(lit)) continue;
      canvas.drawRRect(
        shape,
        Paint()
          ..shader = near
          // The light shows even where the shapes themselves are faint.
          ..color = ink.withValues(
            alpha: presence * (ground ? 0.3 : 0.4 + 0.6 * strength),
          ),
      );
    }
    canvas.restore();
  }

  /// The light at the front that passes over [region], or null without one.
  ui.Shader? _passing(Rect region) {
    final (presence, side) = front ?? (kAlwaysCompleteAnimation, null);
    if (side == null || presence.value <= 0 || presence.value >= 1) return null;
    final (:from, :to) = ShimmerLight.frontOver(
      region,
      LightSweep.wayOf(presence.value, side),
    );
    return ui.Gradient.linear(
      from,
      to + (to - from) * 0.5,
      [
        for (final share in const [0.0, 1.0, 0.0])
          ink.withValues(alpha: ink.a * _near * share),
      ],
      const [0, 0.5, 1],
    );
  }

  ui.Shader _nearLight() => ui.Gradient.radial(
    pointer.at,
    _reach,
    [
      for (final share in const [1.0, 0.62, 0.2, 0.0])
        ink.withValues(alpha: ink.a * _near * pointer.strength * share),
    ],
    const [0, 0.32, 0.68, 1],
  );

  void describe(SemanticsConfiguration config) {
    final label = this.label;
    if (label == null) return;
    config
      ..isSemanticBoundary = true
      ..label = label
      ..textDirection = direction;
  }

  @override
  bool operator ==(Object other) =>
      other is _BoneLook &&
      other.ink == ink &&
      other.surface == surface &&
      other.direction == direction &&
      other.fades == fades &&
      other.pointer == pointer &&
      other.light == light &&
      other.front == front &&
      other.label == label;

  @override
  int get hashCode =>
      Object.hash(ink, surface, direction, fades, pointer, light, front, label);
}

class _Bones extends SingleChildRenderObjectWidget {
  const _Bones({required this.look, required super.child});

  final _BoneLook look;

  @override
  _RenderBones createRenderObject(BuildContext context) => _RenderBones(look);

  @override
  void updateRenderObject(BuildContext context, _RenderBones renderObject) =>
      renderObject.look = look;
}

/// Paints the shapes of its child instead of the child.
class _RenderBones extends RenderProxyBox {
  _RenderBones(this._look);

  _BoneLook _look;
  _BoneLook get look => _look;
  set look(_BoneLook value) {
    if (_look == value) return;
    if (attached) {
      _look.motion.removeListener(markNeedsPaint);
      value.motion.addListener(markNeedsPaint);
    }
    _look = value;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _look.motion.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _look.motion.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => false;

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {}

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    _look.describe(config);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    context.canvas
      ..save()
      ..translate(offset.dx, offset.dy);
    _look.paint(context.canvas, Offset.zero & size, this);
    context.canvas.restore();
  }
}

/// A made up list for a [Shimmer] or [Ghost], with as many rows as the place
/// has room for.
class SampleSliver extends StatelessWidget {
  const SampleSliver({
    required this.rowHeight,
    required this.builder,
    super.key,
  });

  /// About how high a row is, rather too low than too high.
  final double rowHeight;

  /// Builds the sliver with this many rows.
  final Widget Function(BuildContext context, int rows) builder;

  static const _most = 40;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, place) => CustomScrollView(
      primary: false,
      physics: const NeverScrollableScrollPhysics(),
      slivers: [
        builder(context, min(_most, (place.maxHeight / rowHeight).ceil())),
      ],
    ),
  );
}
