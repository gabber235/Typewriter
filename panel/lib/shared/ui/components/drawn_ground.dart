part of "light_front.dart";

/// The light of the page around something, for what [DrawsGround].
@immutable
class PageLight {
  const PageLight._(this._lights);

  /// The light around [context], which it follows.
  factory PageLight.of(BuildContext context) =>
      PageLight._(_LightScope.of(context));

  static const none = PageLight._([]);

  final List<_Light> _lights;

  /// How far the page is drawn, for as long as [thing] on it paints. Null once
  /// it is.
  PageDrawing? _drawingFor(RenderObject thing) {
    final waves = [
      for (final light in _lights)
        if (light.brings) (light, thing.getTransformTo(light._sweep)),
    ];
    return waves.isEmpty ? null : PageDrawing._(waves);
  }

  @override
  bool operator ==(Object other) =>
      other is PageLight && listEquals(other._lights, _lights);

  @override
  int get hashCode => Object.hashAll(_lights);
}

/// Something that paints the ground other things lie on, such as the dots of a
/// canvas or the lines of a timeline.
///
/// While its page arrives, [drawing] tells how much of it is there at each
/// place, as if somebody draws it from the top left to the bottom right. What
/// [Rises] on it follows right behind, wherever it stands. Once the page is
/// there nothing is asked, and it is not painted again.
mixin DrawsGround on RenderBox {
  PageLight _pageLight = .none;

  set pageLight(PageLight value) {
    if (_pageLight == value) return;
    if (attached) _leaveLight();
    _pageLight = value;
    if (attached) _followLight();
  }

  bool _draws = false;

  void _followLight() {
    for (final light in _pageLight._lights) {
      light.grounds.add(this);
      light.addListener(_drawn);
    }
  }

  void _leaveLight() {
    for (final light in _pageLight._lights) {
      light.grounds.remove(this);
      light.removeListener(_drawn);
    }
  }

  void _drawn() {
    final draws = _pageLight._lights.any((light) => light.brings);
    if (draws || _draws) markNeedsPaint();
    _draws = draws;
  }

  /// How far the page is drawn, for as long as this paints. Null once it is.
  PageDrawing? get drawing => _pageLight._drawingFor(this);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _followLight();
  }

  @override
  void detach() {
    _leaveLight();
    super.detach();
  }
}

/// How far a page is drawn now, for places in what paints it.
class PageDrawing {
  const PageDrawing._(this._waves);

  final List<(_Light, Matrix4)> _waves;

  /// How much of the ground at [place] is there, from 0 to 1.
  double groundAt(Offset place) => _waves.fold(1, (least, wave) {
    final (light, toPage) = wave;
    return min(least, light.groundAt(_alongOf(toPage, place)));
  });

  /// How much of the straight line [from] one place [to] another is drawn.
  double lineOf(Offset from, Offset to) => _waves.fold(1, (least, wave) {
    final (light, toPage) = wave;
    final start = _alongOf(toPage, from);
    final way = _alongOf(toPage, to) - start;
    final reached = light.reached - start;
    if (way <= 0) return reached < 0 ? 0 : least;
    return min(least, clampDouble(reached / way, 0, 1));
  });

  /// How far something at [place] rose, see [Rises].
  double risenAt(Offset place) => _waves.fold(1, (least, wave) {
    final (light, toPage) = wave;
    return min(least, light.risenAt(_alongOf(toPage, place)));
  });

  /// How much of the ground below something at [place] can be seen. It makes
  /// room just before that [Lands], and is back once it did.
  double uncoveredAt(Offset place) => _waves.fold(1, (least, wave) {
    final (light, toPage) = wave;
    return min(least, light.uncoveredAt(_alongOf(toPage, place)));
  });

  static double _alongOf(Matrix4 toPage, Offset place) =>
      _Light.alongOf(MatrixUtils.transformPoint(toPage, place));
}

/// Shows [child] only once what lies at each of [places] has landed on the page,
/// for what belongs to that but is drawn over it, such as the handle of a line
/// between two cards.
class StandsWith extends SingleChildRenderObjectWidget {
  const StandsWith({required this.places, required super.child, super.key});

  /// Where what it belongs to begins, seen from [child].
  final List<Offset> places;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderStandsWith(places, PageLight.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderStandsWith)
        ..places = places
        ..light = PageLight.of(context);
}

class _RenderStandsWith extends RenderProxyBox {
  _RenderStandsWith(this._places, this._light);

  static const _stands = Interval(ArrivalFeel.touches, 1);

  List<Offset> _places;
  List<Offset> get places => _places;
  set places(List<Offset> value) {
    if (listEquals(_places, value)) return;
    _places = value;
    if (_waits) markNeedsPaint();
  }

  PageLight _light;
  PageLight get light => _light;
  set light(PageLight value) {
    if (_light == value) return;
    if (attached) _leave();
    _light = value;
    if (attached) _follow();
  }

  /// Whether its page still arrives.
  bool _waits = false;

  void _follow() {
    for (final light in _light._lights) {
      light.addListener(_moved);
    }
    _moved();
  }

  void _leave() {
    for (final light in _light._lights) {
      light.removeListener(_moved);
    }
  }

  void _moved() {
    final waits = _light._lights.any((light) => light.brings);
    if (waits || _waits) markNeedsPaint();
    if (waits == _waits) return;
    _waits = waits;
    markNeedsCompositingBitsUpdate();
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
  bool get alwaysNeedsCompositing => _waits;

  @override
  void paint(PaintingContext context, Offset offset) {
    final drawing = _waits ? _light._drawingFor(this) : null;
    if (drawing == null) {
      layer = null;
      return super.paint(context, offset);
    }
    final shows = _stands.transform(_places.map(drawing.risenAt).min);
    layer = context.pushOpacity(
      offset,
      (shows * 255).round(),
      super.paint,
      oldLayer: layer as OpacityLayer?,
    );
  }
}
