part of "light_front.dart";

/// How it feels when things come to stand on a canvas or a timeline. All of it
/// is here, so it can be made heavier or lighter in one place.
///
/// Times are shares of [PageArrival.takes], or of the turn of one thing.
abstract final class ArrivalFeel {
  /// How much larger something is where it lets go, how much that is at most
  /// on each side in pixels, and how far above its place it is. Heavier is
  /// higher.
  static const nearer = 0.16;
  static const reaches = 16.0;
  static const above = 12.0;

  /// When in its turn it touches the page. Heavier is sooner.
  static const touches = 0.62;

  /// How much it gives when it does, and then comes to rest. Words are on it,
  /// so it only just does.
  static const gives = 0.018;

  /// When in its turn all of it can be seen.
  static const shows = 0.18;

  /// The shadow below it: how far it is off at the highest, how soft and how
  /// strong. It closes as the thing comes down.
  static const shadowFalls = 30.0;
  static const shadowSoft = 12.0;
  static const shadowShows = 0.42;

  /// The same on a light page, where a shadow is seen much sooner.
  static const shadowShowsLight = 0.2;

  /// How large a dot of the ground gets as the wave passes.
  static const dotSwells = 2.4;

  /// How long before something lands the dots below it start to go.
  static const groundClears = 0.06;

  /// When the first row of a timeline starts, and how much later the last one
  /// may be.
  static const rowsLead = 0.06;
  static const rowsLast = 0.32;

  /// How long one row takes, and how much later one starts for every pixel it
  /// is further down.
  static const rowEach = 1 - rowsLead - rowsLast;
  static const rowPerPixel = 0.0014;

  /// When in its row the header is on the ground.
  static const headerRests = 0.72;

  /// When the row starts to be drawn, and when it is drawn up to its end. One
  /// thing on it takes at least [drawsLeast], so it can be seen to grow.
  static const drawsFrom = 0.14;
  static const drawsTo = 0.86;
  static const drawsLeast = 0.28;

  /// The last moment for something to start, and to be drawn.
  static const startsLast = 0.8;
  static const endsLast = 0.92;

  /// How fast words beside a block follow it, in pixels for a whole turn.
  static const wordsFollow = 2400.0;
}

/// Where something that falls is, for how far it is in its turn.
@immutable
class Landing {
  const Landing._(this.height, this._given, this.shown);

  factory Landing.at(double share) {
    final falls = clampDouble(share / ArrivalFeel.touches, 0, 1);
    final after = clampDouble(
      (share - ArrivalFeel.touches) / (1 - ArrivalFeel.touches),
      0,
      1,
    );
    return Landing._(
      // It gets faster on the way down.
      1 - falls * falls,
      sin(after * pi) * (1 - after),
      clampDouble(share / ArrivalFeel.shows, 0, 1),
    );
  }

  /// How far above the page it is, from 1 to 0.
  final double height;
  final double _given;

  /// How much of it can be seen.
  final double shown;

  /// What moves something that is at [area] in the end to where it is now. It
  /// gets no more than [room] out of that place.
  Matrix4 onto(Rect area, {double room = ArrivalFeel.reaches}) {
    final nearer = min(
      ArrivalFeel.nearer,
      min(room, ArrivalFeel.reaches) * 2 / max(1, area.width),
    );
    final scale = 1 + nearer * height - ArrivalFeel.gives * _given;
    final moved = area.center * (1 - scale);
    return Matrix4.translationValues(
      moved.dx,
      moved.dy - min(room, ArrivalFeel.above) * height,
      0,
    )..scaleByDouble(scale, scale, 1, 1);
  }

  /// How much of the ground below something that is at [share] can be seen. It
  /// comes back where that is see-through.
  static double uncoveredAt(double share) => clampDouble(
    (share - ArrivalFeel.touches) / (1 - ArrivalFeel.touches),
    0,
    1,
  );

  /// How large a dot of the ground is, for how far the wave there is. It
  /// swells out of nothing and shrinks back to 1.
  static double dotAt(double share) => share < _swollen
      ? ArrivalFeel.dotSwells * Curves.easeOutCubic.transform(share / _swollen)
      : lerpDouble(
          ArrivalFeel.dotSwells,
          1,
          Curves.easeInOut.transform((share - _swollen) / (1 - _swollen)),
        )!;
  static const _swollen = 0.42;
}

/// The turn of all that stands in one row of a page, such as a track of a
/// timeline. The rows come one after the other, and what is on one comes from
/// the left to the right.
@immutable
class ArrivalRow {
  /// The turn of what stands before the row [id], such as its header.
  ArrivalRow(this.id) : _place = null, _length = 0, _owner = null;

  /// The turn of something from [left] on, [width] wide, on a row of [length].
  /// What stands in an [owner] waits until that is drawn there.
  ArrivalRow.at(
    this.id, {
    required double left,
    required double width,
    required this._length,
    this._owner,
  }) : _place = (from: left, to: left + width);

  final Object id;
  final ({double from, double to})? _place;
  final double _length;
  final ArrivalRow? _owner;

  /// When the row is drawn up to [place].
  double _passes(double place) => lerpDouble(
    ArrivalFeel.drawsFrom,
    ArrivalFeel.drawsTo,
    _length <= 0 ? 0 : clampDouble(place / _length, 0, 1),
  )!;

  /// The part of it that is in sight.
  ({double from, double to})? get _seen => switch (_place) {
    final place? => (
      from: clampDouble(place.from, 0, _length),
      to: clampDouble(place.to, 0, _length),
    ),
    null => null,
  };

  /// When in the turn of the row it starts and is done.
  late final ({double from, double to}) moment = () {
    final seen = _seen;
    if (seen == null) return (from: 0.0, to: ArrivalFeel.headerRests);
    final from = min(
      max(_passes(seen.from), _owner?._drawnAt(seen.from) ?? 0),
      ArrivalFeel.startsLast,
    );
    final to = [
      _passes(seen.to),
      _owner?._drawnAt(seen.to) ?? 0,
      from + ArrivalFeel.drawsLeast,
    ].max;
    return (from: from, to: min(to, ArrivalFeel.endsLast));
  }();

  /// When this is drawn up to [place].
  double _drawnAt(double place) {
    final seen = _seen;
    if (seen == null || seen.to <= seen.from) return moment.from;
    final share = (place - seen.from) / (seen.to - seen.from);
    return lerpDouble(moment.from, moment.to, clampDouble(share, 0, 1))!;
  }

  /// How far it is on its own way when its row is at [share].
  double _onItsWay(double share) =>
      clampDouble((share - moment.from) / (moment.to - moment.from), 0, 1);

  /// How much of it is drawn, from its left end, when its row is at [share].
  double _widthAt(double share) {
    final (place, seen) = (_place!, _seen!);
    final way = _onItsWay(share);
    // The rest of it is out of sight.
    if (way == 1) {
      return place.to -
          place.from +
          (share - moment.to) * ArrivalFeel.wordsFollow;
    }
    return max(0, lerpDouble(seen.from, seen.to, way)! - place.from);
  }

  @override
  bool operator ==(Object other) => other is ArrivalRow && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Something that falls onto the page as it arrives: a little nearer at first,
/// and with a shadow that closes below it. The order is that of [Rises], and
/// like that it moves along with a [LightSweep] around it. What is new on a page
/// that stands is [coming] by itself.
///
/// It can be used from the start. Once a person presses it, or [taken] says
/// they are at it already, it stands in its place at once.
class Lands extends StatelessWidget {
  const Lands({
    required this.child,
    this.along,
    this.within,
    this.shape,
    this.room = double.infinity,
    this.taken = false,
    this.coming,
    super.key,
  });

  /// All that lands along with the same thing does so at the same moment. What
  /// is in an [ArrivalRow] takes its turn there.
  final Object? along;

  /// The place of the thing [child] stands in, seen from [child]. Both land as
  /// one.
  final Rect? within;

  /// The outline of what falls, for its shadow. Null for one without.
  final ShapeBorder? shape;

  /// How far it can get out of its place before something cuts it off.
  final double room;
  final bool taken;

  /// How far it is on its way when it is new here, from 0 to 1. It lands even
  /// when it is [taken], since what a person makes is chosen at once.
  final double? coming;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final lights = _LightScope.of(context);
    return _Landing(
      lights: lights,
      along: along,
      within: within,
      shape: shape,
      room: room,
      shadow: context.colors.shadow.withValues(
        alpha: Theme.of(context).brightness == Brightness.dark
            ? ArrivalFeel.shadowShows
            : ArrivalFeel.shadowShowsLight,
      ),
      taken: taken,
      coming: coming,
      child: _LightScope(lights: const [], beyond: lights, child: child),
    );
  }
}

/// A block on a row that is drawn from its left end to its right one as the
/// page arrives, as if it is recorded very quickly. It keeps its place and its
/// size, and so do the words on it. The rest is as with [Lands].
class Draws extends StatelessWidget {
  const Draws({
    required this.row,
    required this.radius,
    required this.child,
    this.taken = false,
    super.key,
  });

  final ArrivalRow row;
  final BorderRadius radius;
  final bool taken;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final lights = _LightScope.of(context);
    return _Drawing(
      lights: lights,
      row: row,
      radius: radius,
      taken: taken,
      child: _LightScope(lights: const [], beyond: lights, child: child),
    );
  }
}

class _Landing extends SingleChildRenderObjectWidget {
  const _Landing({
    required this.lights,
    required this.along,
    required this.within,
    required this.shape,
    required this.room,
    required this.shadow,
    required this.taken,
    required this.coming,
    required super.child,
  });

  final List<_Light> lights;
  final Object? along;
  final Rect? within;
  final ShapeBorder? shape;
  final double room;
  final Color shadow;
  final bool taken;
  final double? coming;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLanding(lights, along)
        ..within = within
        ..shape = shape
        ..room = room
        ..shadow = shadow
        ..coming = coming
        .._taken = taken && coming == null;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    final landing = (renderObject as _RenderLanding)
      ..along = along
      ..lights = lights
      ..within = within
      ..shape = shape
      ..room = room
      ..shadow = shadow
      ..coming = coming;
    if (taken && coming == null) landing.take();
  }
}

class _RenderLanding extends _RenderArriving {
  _RenderLanding(super._lights, super.along);

  Rect? within;
  ShapeBorder? shape;
  double room = double.infinity;
  late Color shadow;

  @override
  double? _coming;
  double? get coming => _coming;
  set coming(double? value) {
    if (_coming == value) return;
    _coming = value;
    _moved();
  }

  Landing get _now {
    final along = this.along;
    if (along is! ArrivalRow) return Landing.at(share);
    return Landing.at(along._onItsWay(share));
  }

  @override
  int get _alpha => (_now.shown * 255).round();

  /// Below what falls, painted once and then only moved.
  final _shadow = LayerHandle<OpacityLayer>();
  final _shadowPlace = LayerHandle<OffsetLayer>();

  int _shadowAlphaOf(Landing now) =>
      (255 *
              now.shown *
              now.shown *
              // The last bit slips away below its edge.
              clampDouble(now.height * 3, 0, 1))
          .round();

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_arrives || shape == null) {
      _shadow.layer = null;
      _shadowPlace.layer = null;
    } else {
      final now = _now;
      context.pushLayer(
        _shadowPlace.layer = OffsetLayer(
          offset: Offset(0, ArrivalFeel.shadowFalls * now.height),
        ),
        (context, offset) => context.pushLayer(
          _shadow.layer = OpacityLayer(alpha: _shadowAlphaOf(now)),
          (context, offset) => context.canvas.drawPath(
            shape!.getOuterPath(offset & size),
            Paint()
              ..color = shadow
              ..maskFilter = const MaskFilter.blur(
                BlurStyle.normal,
                ArrivalFeel.shadowSoft,
              ),
          ),
          offset,
        ),
        offset,
      );
    }
    super.paint(context, offset);
  }

  @override
  OffsetLayer updateCompositedLayer({
    required covariant TransformLayer? oldLayer,
  }) {
    final now = _now;
    _shown.layer?.alpha = (now.shown * 255).round();
    _shadow.layer?.alpha = _shadowAlphaOf(now);
    _shadowPlace.layer?.offset = Offset(
      0,
      ArrivalFeel.shadowFalls * now.height,
    );
    return (oldLayer ?? TransformLayer())
      ..transform = now.onto(within ?? Offset.zero & size, room: room);
  }

  @override
  void dispose() {
    _shadow.layer = null;
    _shadowPlace.layer = null;
    super.dispose();
  }
}

class _Drawing extends SingleChildRenderObjectWidget {
  const _Drawing({
    required this.lights,
    required this.row,
    required this.radius,
    required this.taken,
    required super.child,
  });

  final List<_Light> lights;
  final ArrivalRow row;
  final BorderRadius radius;
  final bool taken;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderDrawing(lights, row)
        ..radius = radius
        .._taken = taken;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    final drawing = (renderObject as _RenderDrawing)
      ..along = row
      ..lights = lights
      ..radius = radius;
    if (taken) drawing.take();
  }
}

class _RenderDrawing extends _RenderArriving {
  _RenderDrawing(super._lights, super.along);

  late BorderRadius radius;

  RRect get _drawn {
    final area =
        Offset.zero & Size((along! as ArrivalRow)._widthAt(share), size.height);
    return radius.toRRect(area).scaleRadii();
  }

  @override
  int get _alpha => 255;

  final _clip = LayerHandle<ClipRRectLayer>();

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_arrives) {
      _clip.layer = null;
      return super.paint(context, offset);
    }
    context.pushLayer(
      _clip.layer = ClipRRectLayer(clipRRect: _drawn.shift(offset)),
      super.paint,
      offset,
    );
  }

  @override
  OffsetLayer updateCompositedLayer({
    required covariant OffsetLayer? oldLayer,
  }) {
    _clip.layer?.clipRRect = _drawn;
    return oldLayer ?? OffsetLayer();
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }
}
