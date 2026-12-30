import "package:typewriter_panel/typewriter_panel.dart";

part "character_stage.g.dart";

/// Knows which typewriters are about to leave, so the one that comes in the
/// same place can be the same one.
@Riverpod(keepAlive: true)
CharacterStage characterStage(Ref ref) => CharacterStage();

class CharacterStage {
  final _leaving = <CharacterPart>[];

  /// The one that leaves [place], if any.
  CharacterPart? _from(Rect place) => _leaving
      .where((part) => part.play != null && part._leaves(place))
      .lastOrNull;
}

/// One appearance of the typewriter. It performs with its [play], and has none
/// after it handed that over to another part.
class CharacterPart extends ChangeNotifier {
  CharacterPart({
    required this._stage,
    required CharacterPlay play,
    required TickerProvider vsync,
  }) {
    _play = play..addListener(notifyListeners);
    var before = Duration.zero;
    _clock = vsync.createTicker((now) {
      // It starts at zero again after it stopped.
      final passed = now < before ? now : now - before;
      before = now;
      _advance(passed);
    });
  }

  final CharacterStage _stage;
  late final Ticker _clock;

  /// Calm, and at its place without swinging past it.
  static const _pull = 130.0;
  static const _hold = 23.0;
  static const _appears = Duration(milliseconds: 220);

  /// The longest step it takes at once, after a time without frames.
  static const _longestStep = Duration(milliseconds: 34);

  CharacterPlay? _play;
  CharacterPlay? get play => _play;

  RenderBox? _box;

  /// The place it leaves, which only has its size once it is laid out.
  Rect? Function()? _place;

  /// Where it comes from without another one, in shares of its size.
  Offset comesFrom = Offset.zero;

  /// Where it set off, in the window, or null when that is [comesFrom].
  Rect? _from;

  /// How far it is from there to its own place.
  double _way = 0;
  double _speed = 0;

  double _strength = 0;
  bool _goes = false;

  bool get _settled => (_way - _end).abs() < 0.0005 && _speed.abs() < 0.001;
  double get _end => _goes && _from == null ? 0 : 1;

  TypewriterAct _act = TypewriterAct.idle;
  TypewriterAct get act => _act;
  set act(TypewriterAct act) {
    _act = act;
    if (!_goes) _play?.perform(act);
  }

  /// Does [act] as if it began [since] seconds ago.
  void actSince(TypewriterAct act, double since) {
    _act = act;
    _since = since;
    // It was there all that time.
    _way = _strength = 1;
    _play?.performSince(act, since);
  }

  /// How long it did its act when it came, or null to go on from another one.
  double? _since;

  bool _ownPage = true;
  bool get ownPage => _ownPage;
  set ownPage(bool ownPage) {
    _ownPage = ownPage;
    if (!_goes) _play?.ownPage = ownPage;
  }

  bool _still = false;
  bool get still => _still;
  set still(bool still) {
    if (_still == still) return;
    _still = still;
    _play?.still = still;
    _start();
  }

  void _start() {
    if (!_clock.isActive) unawaited(_clock.start());
  }

  /// Comes into its place. It is the one that leaves there now, if there is.
  void arrive(Rect? Function() place) {
    _goes = false;
    _stage._leaving.remove(this);
    _start();
    // Only after this frame everybody has said whether they leave.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || _goes) return;
      final here = place();
      if (here == null) return;
      final other = _stage._from(here);
      if (other != null) _takeFrom(other);
    });
  }

  void _takeFrom(CharacterPart other) {
    final from = other.shown;
    final play = other._give();
    if (play == null) return;
    _play?.removeListener(notifyListeners);
    _play?.dispose();
    _play = play
      ..addListener(notifyListeners)
      ..ownPage = _ownPage
      ..still = _still
      ..perform(_act);
    if (_since case final since?) play.performSince(_act, since);
    _strength = 1;
    if (from == null || _still || _since != null) {
      _way = 1;
    } else {
      _from = from;
      _way = 0;
    }
    _speed = 0;
    notifyListeners();
  }

  CharacterPlay? _give() {
    final play = _play?..removeListener(notifyListeners);
    _play = null;
    _stage._leaving.remove(this);
    notifyListeners();
    return play;
  }

  /// Makes room for whatever comes in [place].
  void leave(Rect? Function() place) {
    _goes = true;
    _place = place;
    if (_play != null) _stage._leaving.add(this);
    _start();
  }

  bool _leaves(Rect place) => switch (_place?.call()) {
    final here? =>
      (here.topLeft - place.topLeft).distance < 1 &&
          (here.bottomRight - place.bottomRight).distance < 1,
    null => false,
  };

  void _advance(Duration passed) {
    final play = _play;
    if (play == null) return;
    play.advance(passed);
    final step = passed > _longestStep ? _longestStep : passed;
    final seconds = step.inMicroseconds / Duration.microsecondsPerSecond;
    if (_settled) {
      _way = _end;
      _speed = 0;
    } else {
      const parts = 4;
      final part = seconds / parts;
      for (var i = 0; i < parts; i++) {
        _speed += ((_end - _way) * _pull - _speed * _hold) * part;
        _way += _speed * part;
      }
    }
    final change = step.inMicroseconds / _appears.inMicroseconds;
    _strength = clampDouble(_strength + (_goes ? -change : change), 0, 1);
    if (!_still) return;
    // It holds its pose, so there is nothing more to do once it is there.
    _way = 1;
    if (_strength == (_goes ? 0 : 1)) _clock.stop();
    notifyListeners();
  }

  /// Where it is drawn now, in the window.
  Rect? get shown {
    final box = _box;
    if (box == null || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(box.getTransformTo(null), _areaOn(box));
  }

  Rect _areaOn(RenderBox box) {
    final own = Offset.zero & box.size;
    if (_way == 1) return own;
    final from = switch (_from) {
      final from? => MatrixUtils.inverseTransformRect(
        box.getTransformTo(null),
        from,
      ),
      null => own.shift(comesFrom.scale(own.width, own.height)),
    };
    return Rect.lerp(from, own, _way)!;
  }

  void _paint(PaintingContext context, Offset offset, RenderBox box) {
    final play = _play;
    if (play == null || _strength == 0) return;
    final area = _areaOn(box);
    context.pushOpacity(offset + area.topLeft, (_strength * 255).round(), (
      context,
      offset,
    ) {
      context.canvas
        ..save()
        ..translate(offset.dx, offset.dy);
      play.draw(context.canvas, area.size);
      context.canvas.restore();
    });
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _stage._leaving.remove(this);
    _clock.dispose();
    _play?.dispose();
    super.dispose();
  }
}

/// Draws a [CharacterPart], also while it is on its way here.
class CharacterView extends LeafRenderObjectWidget {
  const CharacterView(this.part, {super.key});

  final CharacterPart part;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderCharacter(part);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderCharacter).part = part;
}

class _RenderCharacter extends RenderBox {
  _RenderCharacter(this._part);

  CharacterPart _part;
  CharacterPart get part => _part;
  set part(CharacterPart value) {
    if (_part == value) return;
    if (attached) {
      _let(_part);
      _take(value);
    }
    _part = value;
    markNeedsPaint();
  }

  void _take(CharacterPart part) => part
    .._box = this
    ..addListener(markNeedsPaint);

  void _let(CharacterPart part) {
    if (part._box == this) part._box = null;
    if (!part._disposed) part.removeListener(markNeedsPaint);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _take(_part);
  }

  @override
  void detach() {
    _let(_part);
    super.detach();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) =>
      _part._paint(context, offset, this);
}
