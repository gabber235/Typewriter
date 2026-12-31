import "dart:ui" as ui;

import "package:typewriter_panel/typewriter_panel.dart";

part "drawn_ground.dart";
part "landing.dart";

/// Which part of something stands while a front of light crosses its place.
enum LightSide {
  /// What the front brings. It stands where the front has been.
  behind,

  /// What the front takes. It stands where the front has not been yet.
  ahead,
}

/// Lets a front of light bring [child] or take it away, the same way the light
/// of a [Shimmer] runs.
///
/// Two of these on one place, with opposite sides and presences that add up to
/// 1, turn one thing into the other without ever showing both. It only paints,
/// so a large page is neither built nor laid out for it. What [Rises] in
/// [child] comes up one after the other as the front reaches it.
class LightSweep extends StatelessWidget {
  const LightSweep({
    required this.presence,
    required this.side,
    required this.child,
    this.rising,
    this.least = 0,
    this.inPlace = false,
    this.place,
    super.key,
  });

  /// How much of [child] stands, from 0 to 1.
  final Animation<double> presence;
  final LightSide side;

  /// How far all that [Rises] in [child] is. It can still go on once the front
  /// has passed, and goes along with [presence] when it is left out.
  final Animation<double>? rising;

  /// How much [child] shows where it does not stand yet, from 0 to 1.
  final double least;

  /// Whether [child] grows out of its own shapes, so nothing in it may move.
  final bool inPlace;

  /// What takes turns with it in the same place.
  final LightPlace? place;
  final Widget child;

  /// How far the front is on its way while [presence] of something stands on
  /// [side] of it.
  static double wayOf(double presence, LightSide side) => _pace.transform(
    clampDouble(side == LightSide.behind ? presence : 1 - presence, 0, 1),
  );

  /// It leaves at once and comes to rest.
  static const _pace = Cubic(0.3, 0.25, 0.3, 1);

  @override
  Widget build(BuildContext context) => _LightHolder(
    inPlace: inPlace,
    place: place,
    child: child,
    builder: (light, child) => _BoxSweep(
      presence: presence,
      rising: rising ?? presence,
      side: side,
      least: least,
      light: light,
      child: child,
    ),
  );
}

/// A place where one thing gives way to another, each in a [LightSweep] of its
/// own. When a wave draws the one that comes, the other goes along with it.
class LightPlace {
  final _lights = <_Light>{};
}

/// A [LightSweep] for a sliver. The front crosses all that is left of the
/// screen, however short the sliver is.
class SliverLightSweep extends StatelessWidget {
  const SliverLightSweep({
    required this.presence,
    required this.side,
    required this.sliver,
    this.inPlace = false,
    super.key,
  });

  final Animation<double> presence;
  final LightSide side;

  /// See [LightSweep.inPlace].
  final bool inPlace;
  final Widget sliver;

  @override
  Widget build(BuildContext context) => _LightHolder(
    inPlace: inPlace,
    child: sliver,
    builder: (light, sliver) => _SliverSweep(
      presence: presence,
      side: side,
      light: light,
      child: sliver,
    ),
  );
}

/// Lets the light pass once over [child] when it is there for the first time.
///
/// It does nothing when [child] comes with something larger that arrives, or
/// waits below a cover, so nothing ever arrives twice.
class FirstLight extends StatefulWidget {
  const FirstLight({required this.child, super.key});

  final Widget child;

  @override
  State<FirstLight> createState() => _FirstLightState();
}

class _FirstLightState extends State<FirstLight>
    with SingleTickerProviderStateMixin {
  AnimationController? _presence;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_presence != null) return;
    final comesAlong = _LightScope.arrivesAround(context);
    _presence = AnimationController(
      vsync: SteadyTickers(this),
      duration: MediaQuery.disableAnimationsOf(context)
          ? const Duration(milliseconds: 140)
          : PageArrival.takes,
      value: comesAlong ? 1 : 0,
    );
    if (!comesAlong) unawaited(_presence!.forward());
  }

  @override
  void dispose() {
    _presence?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LightSweep(
    presence: _presence!.drive(CurveTween(curve: PageArrival.front)),
    rising: _presence,
    side: LightSide.behind,
    child: widget.child,
  );
}

/// One of the things a page is there for, such as a book of the library or a
/// row of a list. It comes up out of the page in one wave with the others, from
/// the top left to the bottom right. The wave finds its order from where they
/// stand, so nothing has to be counted.
///
/// A small text that belongs to them, such as the heading of a group, is part
/// of the wave as well. What stays the same from page to page, such as the
/// sidebar and bars, only comes with the light.
///
/// It moves only along with a [LightSweep] around it. What a list builds as it
/// scrolls, what comes back and what changes in place stay still, and nothing
/// is laid out or painted again for it. It can be used where it will stand
/// from the start. A part of something that rises goes along with that.
class Rises extends StatelessWidget {
  const Rises({required this.child, this.along, super.key});

  /// All that rises along with the same thing comes up as one, such as the
  /// cells of a row.
  final Object? along;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final lights = _LightScope.of(context);
    return _Rising(
      lights: lights,
      along: along,
      child: _LightScope(lights: const [], beyond: lights, child: child),
    );
  }
}

/// Keeps the light of the page away from [child], which lies somewhere else,
/// such as in a popup.
class OutOfLight extends StatelessWidget {
  const OutOfLight({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _LightScope(lights: const [], child: child);
}

/// Where a light is now, for what [Rises] in it.
class _Light extends ChangeNotifier {
  _Swept? _sweep;
  bool inPlace = false;

  double get _rising => _sweep?._rising.value ?? 1;

  /// Whether nothing comes or goes with it.
  bool get stands => _rising >= 1;

  /// Whether it brings something that may move.
  bool get brings => switch (_sweep) {
    final sweep? =>
      !inPlace &&
          !sweep._even &&
          sweep._side == LightSide.behind &&
          _rising < 1,
    null => false,
  };

  /// When each part starts, as a share of the whole way. All of one arrival
  /// keep theirs, so none of them jumps when another one comes or goes.
  final _starts = <Object, double>{};

  /// Parts that showed for the first time in the last frame. Hidden pages have
  /// parts as well, which never get here.
  final _waiting = <_RenderArriving>{};

  /// How long one part is on its way, as a share of the whole.
  static const _each = 0.47;

  /// The last part starts so that it still comes to rest in time.
  static const _lastStart = 1 - _each;

  /// The time the wave takes for one pixel down. The rows of a list come one
  /// clearly after the other.
  static const _perPixel = 0.0009;

  /// How much of that it takes for one pixel to the right, so that a grid comes
  /// along its diagonal.
  static const _across = 0.6;

  /// What paints the ground of the page. Things on it wait until it is there.
  final grounds = <DrawsGround>{};

  /// How long the ground at one place takes, and how far behind it the things
  /// there start, as shares of the whole.
  static const _groundEach = 0.24;
  static const _lead = 0.05;

  /// With ground on it the wave crosses the whole page, so what lies there comes
  /// along with the ground around it.
  double get _groundPace =>
      (_lastStart - _lead) /
      max(1, alongOf(_sweep!.region.bottomRight(Offset.zero)));

  /// How far along the wave [place] on the page is.
  static double alongOf(Offset place) => place.dy + place.dx * _across;

  /// How far the ground is drawn, along the wave.
  double get reached => _rising / _groundPace;

  double groundAt(double along) =>
      clampDouble((_rising - along * _groundPace) / _groundEach, 0, 1);

  double risenAt(double along) =>
      clampDouble((_rising - _startsAt(along)) / _each, 0, 1);

  double _startsAt(double along) =>
      clampDouble(_lead + along * _groundPace, 0, _lastStart);

  /// How much of the ground below something that starts [along] the wave can be
  /// seen. It is gone just before that shows, so nothing shines through it.
  double uncoveredAt(double along) => max(
    clampDouble((_startsAt(along) - _rising) / ArrivalFeel.groundClears, 0, 1),
    Landing.uncoveredAt(risenAt(along)),
  );

  /// The light goes ahead of the wave over a ground, so the ground is never
  /// dimmed: it comes by being drawn.
  ({Offset from, Offset to}) get _aheadOfWave {
    const way = Offset(_across, 1);
    final from = way * (reached / alongOf(way));
    return (from: from, to: from + way * (_ahead / alongOf(way)));
  }

  /// Whether it draws a ground now. A page that waits to come does not yet.
  bool get _draws => grounds.isNotEmpty && brings && _rising > 0;

  /// The light that draws the ground in this one, which can be another one
  /// around or in it, such as that of a page around what it loads.
  _Light? get _drawsHere => [this, ...?place?._lights]
      .expand((light) => light.grounds)
      .expand((ground) => ground._pageLight._lights)
      .firstWhereOrNull((light) => light._draws);

  LightPlace? _place;
  LightPlace? get place => _place;
  set place(LightPlace? value) {
    if (_place == value) return;
    _place?._lights.remove(this);
    _place = value?.._lights.add(this);
  }

  @override
  void dispose() {
    place = null;
    super.dispose();
  }

  /// How far ahead of the wave the light begins, along it.
  static const _ahead = 500.0;

  /// Where the wave starts, and how fast it goes. All of one arrival share it.
  ({double from, double pace})? _wave;

  /// The same for the rows of a page, see [ArrivalRow].
  ({double from, double pace})? _rowWave;

  void _takeRowTurns(Iterable<_RenderArriving> parts) {
    final places = <Object, double>{};
    for (final part in parts) {
      final at = part.localToGlobal(Offset.zero, ancestor: _sweep).dy;
      places.update(part.turn, (it) => min(it, at), ifAbsent: () => at);
    }
    if (places.isEmpty) return;
    final wave = _rowWave ??= () {
      final from = places.values.min;
      final way = places.values.max - from;
      return (
        from: from,
        pace: min(ArrivalFeel.rowPerPixel, ArrivalFeel.rowsLast / max(1, way)),
      );
    }();
    for (final MapEntry(key: turn, value: at) in places.entries) {
      _starts.putIfAbsent(
        turn,
        () =>
            ArrivalFeel.rowsLead +
            clampDouble((at - wave.from) * wave.pace, 0, ArrivalFeel.rowsLast),
      );
    }
  }

  void _takeTurns() {
    if (_waiting.isEmpty) return;
    _takeRowTurns(
      _waiting.where((part) => part.attached && part.along is ArrivalRow),
    );
    final places = <Object, double>{};
    for (final part in _waiting) {
      if (!part.attached || part.along is ArrivalRow) continue;
      final at = part.localToGlobal(Offset.zero, ancestor: _sweep);
      final along = alongOf(at);
      places.update(part.turn, (it) => min(it, along), ifAbsent: () => along);
    }
    _waiting.clear();
    if (places.isEmpty) return;
    // A long page comes in the same time, only faster.
    final wave = _wave ??= () {
      if (grounds.isNotEmpty) {
        final pace = _groundPace;
        return (from: -_lead / pace, pace: pace);
      }
      final from = places.values.min;
      final way = places.values.max - from;
      return (from: from, pace: min(_perPixel, _lastStart / max(1, way)));
    }();
    for (final MapEntry(key: turn, value: along) in places.entries) {
      _starts.putIfAbsent(
        turn,
        // What shows up on the way joins in, and never starts halfway. On a
        // ground something stood in for it until then.
        () => clampDouble(
          (along - wave.from) * wave.pace,
          grounds.isEmpty ? min(_rising, _lastStart) : 0,
          _lastStart,
        ),
      );
    }
  }

  /// How far [part] is on its way, from 0 to 1.
  double shareOf(_RenderArriving part) {
    if (!brings) return 1;
    final start = _starts[part.turn];
    if (start == null) {
      _waiting.add(part);
      return 0;
    }
    final takes = part.along is ArrivalRow ? ArrivalFeel.rowEach : _each;
    return clampDouble((_rising - start) / takes, 0, 1);
  }

  /// How much of [part] the front still has to bring.
  double missingOf(RenderBox part) {
    final sweep = _sweep;
    if (sweep == null || !brings) return 0;
    final at = MatrixUtils.transformPoint(
      part.getTransformTo(sweep),
      Offset(0, part.size.height / 2),
    );
    return sweep.missingAt(at) * (1 - sweep._least);
  }

  void moved() {
    if (brings) {
      _takeTurns();
    } else {
      _starts.clear();
      _waiting.clear();
      _wave = _rowWave = null;
    }
    notifyListeners();
  }
}

/// The lights around a part, from the closest one out.
class _LightScope extends InheritedWidget {
  const _LightScope({
    required this.lights,
    required super.child,
    this.beyond = const [],
  });

  final List<_Light> lights;

  /// Those that something around this already rises with.
  final List<_Light> beyond;

  static List<_Light> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LightScope>()?.lights ??
      const [];

  /// Whether something around [context] arrives, or still waits to.
  static bool arrivesAround(BuildContext context) =>
      switch (context.getInheritedWidgetOfExactType<_LightScope>()) {
        final scope? => [
          ...scope.lights,
          ...scope.beyond,
        ].any((light) => !light.stands),
        null => false,
      };

  @override
  bool updateShouldNotify(_LightScope oldWidget) =>
      !listEquals(lights, oldWidget.lights);
}

class _LightHolder extends HookWidget {
  const _LightHolder({
    required this.inPlace,
    required this.child,
    required this.builder,
    this.place,
  });

  final bool inPlace;
  final LightPlace? place;
  final Widget child;
  final Widget Function(_Light light, Widget child) builder;

  @override
  Widget build(BuildContext context) {
    final light = useMemoized(_Light.new)
      ..inPlace = inPlace
      ..place = place;
    useEffect(() => light.dispose, [light]);
    return builder(
      light,
      _LightScope(lights: [light, ..._LightScope.of(context)], child: child),
    );
  }
}

class _Rising extends SingleChildRenderObjectWidget {
  const _Rising({
    required this.lights,
    required this.along,
    required super.child,
  });

  final List<_Light> lights;
  final Object? along;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderRising(lights, along);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderRising)
        ..along = along
        ..lights = lights;
}

/// A part of a page that comes in its turn. While it does it has layers of its
/// own, so it changes without being painted again.
abstract class _RenderArriving extends RenderProxyBox {
  _RenderArriving(this._lights, this.along);

  Object? along;

  /// What it shares its turn with.
  Object get turn => along ?? this;

  List<_Light> _lights;
  List<_Light> get lights => _lights;
  set lights(List<_Light> value) {
    if (listEquals(_lights, value)) return;
    if (attached) _leave();
    _lights = value;
    if (attached) _follow();
  }

  /// Whether a person works with it, who never waits for it.
  bool _taken = false;

  /// Lets it stand at once, for the rest of this arrival.
  void take() {
    if (!_arrives) return;
    _taken = true;
    _moved();
  }

  bool _arrives = false;

  /// How far it is when it comes by itself, on a page that stands. Null when it
  /// does not.
  double? get _coming => null;

  void _follow() {
    for (final light in _lights) {
      light.addListener(_moved);
    }
    _moved();
  }

  void _leave() {
    for (final light in _lights) {
      light.removeListener(_moved);
    }
  }

  void _moved() {
    final brings = _coming != null || _lights.any((light) => light.brings);
    if (!brings) _taken = false;
    final arrives = brings && !_taken;
    if (!arrives && !_arrives) return;
    if (arrives != _arrives) {
      _arrives = arrives;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsCompositedLayerUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _follow();
  }

  @override
  void detach() {
    _leave();
    super.detach();
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (event is PointerDownEvent) take();
  }

  /// How far it is in its turn, from 0 to 1.
  double get share => _lights.fold(
    _coming ?? 1,
    (share, light) => min(share, light.shareOf(this)),
  );

  /// How visible it is while it arrives.
  final _shown = LayerHandle<OpacityLayer>();
  int get _alpha;

  @override
  bool get isRepaintBoundary => _arrives;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_arrives) {
      _shown.layer = null;
      return super.paint(context, offset);
    }
    final shown = _shown.layer ??= OpacityLayer();
    context.pushLayer(shown..alpha = _alpha, super.paint, offset);
  }

  @override
  void dispose() {
    _shown.layer = null;
    super.dispose();
  }
}

class _RenderRising extends _RenderArriving {
  _RenderRising(super._lights, super.along);

  /// How far it comes up, and how small it starts. Far enough to follow, and
  /// near enough to know at once where it will stand.
  static const _way = 36.0;
  static const _smallest = 0.92;

  /// It is all there before it is at its place, so its way can be seen.
  static const _shows = Interval(0, 0.35);

  @override
  int get _alpha => (_shows.transform(share) * 255).round();

  @override
  OffsetLayer updateCompositedLayer({
    required covariant TransformLayer? oldLayer,
  }) {
    var missing = 1 - Curves.easeOutCubic.transform(share);
    var scale = 1.0;
    // The cells of a row would come apart when the light reaches each at
    // another moment, or when each grows by itself.
    if (along == null) {
      for (final light in _lights) {
        missing = max(missing, light.missingOf(this));
      }
      scale -= (1 - _smallest) * missing;
    }
    _shown.layer?.alpha = _alpha;
    final middle = size.center(Offset.zero) * (1 - scale);
    return (oldLayer ?? TransformLayer())
      ..transform = (Matrix4.translationValues(
        middle.dx,
        middle.dy + _way * missing,
        0,
      )..scaleByDouble(scale, scale, 1, 1));
  }
}

class _BoxSweep extends SingleChildRenderObjectWidget {
  const _BoxSweep({
    required this.presence,
    required this.rising,
    required this.side,
    required this.least,
    required this.light,
    required super.child,
  });

  final Animation<double> presence;
  final Animation<double> rising;
  final LightSide side;
  final double least;
  final _Light light;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderLightSweep(
    presence: presence,
    rising: rising,
    side: side,
    least: least,
    even: MediaQuery.disableAnimationsOf(context),
    solid: Theme.of(context).colorScheme.surface,
    light: light,
  );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderLightSweep).look(
        presence: presence,
        rising: rising,
        side: side,
        least: least,
        even: MediaQuery.disableAnimationsOf(context),
        solid: Theme.of(context).colorScheme.surface,
      );
}

class _SliverSweep extends SingleChildRenderObjectWidget {
  const _SliverSweep({
    required this.presence,
    required this.side,
    required this.light,
    required super.child,
  });

  final Animation<double> presence;
  final LightSide side;
  final _Light light;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSliverLightSweep(
        presence: presence,
        side: side,
        even: MediaQuery.disableAnimationsOf(context),
        solid: Theme.of(context).colorScheme.surface,
        light: light,
      );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderSliverLightSweep).look(
        presence: presence,
        rising: presence,
        side: side,
        even: MediaQuery.disableAnimationsOf(context),
        solid: Theme.of(context).colorScheme.surface,
      );
}

mixin _Swept on RenderObject {
  late Animation<double> _presence;
  late Animation<double> _rising;
  late LightSide _side;
  double _least = 0;
  late bool _even;
  late Color _solid;
  late final _Light _light;

  /// How large the place is that the front crosses.
  Size get region;

  void look({
    required Animation<double> presence,
    required Animation<double> rising,
    required LightSide side,
    required bool even,
    required Color solid,
    double least = 0,
  }) {
    _solid = solid;
    _least = least;
    if (_rising != rising) {
      if (attached) {
        _rising.removeListener(_light.moved);
        rising.addListener(_light.moved);
      }
      _rising = rising;
    }
    if (_presence != presence) {
      if (attached) {
        _presence.removeListener(_moved);
        presence.addListener(_moved);
      }
      _presence = presence;
    } else if (_side == side && _even == even) {
      return;
    }
    _side = side;
    _even = even;
    _moved();
  }

  bool _composited = false;

  void _moved() {
    final value = _presence.value;
    if (value <= 0 || value >= 1) _wave = null;
    final composited = (value > 0 || _least > 0) && value < 1;
    if (_composited != composited) {
      _composited = composited;
      markNeedsCompositingBitsUpdate();
    }
    markNeedsPaint();
    _light.moved();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _presence.addListener(_moved);
    _rising.addListener(_light.moved);
    _moved();
  }

  @override
  void detach() {
    _presence.removeListener(_moved);
    _rising.removeListener(_light.moved);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => _composited;

  /// Shadows and focus rings reach a little out of the place.
  static const _around = 64.0;

  /// Whose wave this goes along with, for as long as it is on its way.
  _Light? _wave;

  /// Where the front is, or null when it is past everything here.
  ({Offset from, Offset to})? get _front {
    const inset = Offset(_around, _around);
    final turned = switch (_side) {
      LightSide.behind => AnimationStatus.reverse,
      LightSide.ahead => AnimationStatus.forward,
    };
    if (_presence.status != turned) {
      _wave ??= _light._drawsHere;
    } else {
      _wave = null;
    }
    if (_wave case final wave?) {
      if (!wave.brings) return null;
      final (:from, :to) = wave._aheadOfWave;
      final here = wave == _light
          ? Matrix4.identity()
          : wave._sweep!.getTransformTo(this);
      return (
        from: MatrixUtils.transformPoint(here, from) + inset,
        to: MatrixUtils.transformPoint(here, to) + inset,
      );
    }
    return ShimmerLight.frontOver(
      inset & region,
      LightSweep.wayOf(_presence.value, _side),
    );
  }

  /// The part of the front that [child] changes in. What leaves is gone in the
  /// half that goes ahead, and what comes shows in the half after it, so no
  /// place ever shows both.
  ({Offset from, Offset to}) _halfOf(({Offset from, Offset to}) front) {
    final middle = Offset.lerp(front.from, front.to, 0.5)!;
    return switch (_side) {
      LightSide.behind => (from: front.from, to: middle),
      LightSide.ahead => (from: middle, to: front.to),
    };
  }

  /// How much of all of it shows without a front, with its own half of the time
  /// for the same reason.
  double get _evenly => clampDouble(_presence.value * 2 - 1, 0, 1);

  /// How much the front still has to bring at [place].
  double missingAt(Offset place) {
    final front = _front;
    if (front == null) return 0;
    final (:from, :to) = _halfOf(front);
    final edge = to - from;
    final past = place + const Offset(_around, _around) - from;
    return clampDouble(
      (past.dx * edge.dx + past.dy * edge.dy) / edge.distanceSquared,
      0,
      1,
    );
  }

  void sweep(
    PaintingContext context,
    Offset offset,
    PaintingContextCallback paint,
  ) {
    final presence = _presence.value;
    if (presence <= 0 && _least == 0) {
      layer = null;
      return;
    }
    if (presence >= 1) {
      layer = null;
      return paint(context, offset);
    }
    if (_even) {
      layer = context.pushOpacity(
        offset,
        (ui.lerpDouble(_least, 1, _evenly)! * 255).round(),
        paint,
        oldLayer: switch (layer) {
          final OpacityLayer before => before,
          _ => null,
        },
      );
      return;
    }
    final front = _front;
    if (front == null) {
      layer = null;
      if (_side == LightSide.behind) paint(context, offset);
      return;
    }
    final mask = (offset & region).inflate(_around);
    // Only how opaque they are matters.
    final there = _solid;
    final gone = _solid.withValues(alpha: _least);
    final (first, last) = switch (_side) {
      LightSide.behind => (there, gone),
      LightSide.ahead => (gone, there),
    };
    final (:from, :to) = _halfOf(front);
    final swept = switch (layer) {
      final ShaderMaskLayer before => before,
      _ => ShaderMaskLayer(),
    };
    context.pushLayer(
      layer = swept
        ..shader = ui.Gradient.linear(from, to, [first, last])
        ..maskRect = mask
        ..blendMode = BlendMode.dstIn,
      paint,
      offset,
    );
  }
}

class _RenderLightSweep extends RenderProxyBox with _Swept {
  _RenderLightSweep({
    required Animation<double> presence,
    required Animation<double> rising,
    required LightSide side,
    required double least,
    required bool even,
    required Color solid,
    required _Light light,
  }) {
    _light = light.._sweep = this;
    _solid = solid;
    _presence = presence;
    _rising = rising;
    _side = side;
    _least = least;
    _even = even;
  }

  @override
  Size get region => size;

  @override
  void paint(PaintingContext context, Offset offset) =>
      sweep(context, offset, super.paint);
}

class _RenderSliverLightSweep extends RenderProxySliver with _Swept {
  _RenderSliverLightSweep({
    required Animation<double> presence,
    required LightSide side,
    required bool even,
    required Color solid,
    required _Light light,
  }) {
    _light = light.._sweep = this;
    _solid = solid;
    _presence = presence;
    _rising = presence;
    _side = side;
    _even = even;
  }

  @override
  Size get region =>
      Size(constraints.crossAxisExtent, constraints.remainingPaintExtent);

  @override
  void paint(PaintingContext context, Offset offset) =>
      sweep(context, offset, super.paint);
}
