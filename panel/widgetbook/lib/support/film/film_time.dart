import "package:typewriter_panel/typewriter_panel.dart";

/// Makes the frames of one story by itself, so it can be stopped, slowed down
/// and played again while the rest of Widgetbook goes on.
///
/// Flutter has one clock for everything on the screen. While a film is [open],
/// what a story animates only goes on in a [step], and always with the same
/// time in each. So the hundredth step after a start looks the same every time.
/// The frames of the screen in between only show what the last step left.
///
/// Nothing tells whose animation it is, so whatever starts while the story runs
/// goes with the story. When the story is [hold]ing, its own animations are
/// muted, so what is left then belongs to Widgetbook and goes on with the
/// screen.
mixin FilmTime on WidgetsBinding {
  /// The one of this app, or null where the app runs on the usual clock.
  static FilmTime? get maybe => switch (WidgetsBinding.instance) {
    final FilmTime time => time,
    _ => null,
  };

  /// How long the story runs, on its own clock.
  Duration _story = Duration.zero;

  /// How long the screen runs.
  Duration _screen = Duration.zero;
  Duration? _shown;

  bool _open = false;
  bool _holds = false;
  bool _steps = false;
  _Moving? _running;
  var _painted = Completer<void>();

  /// What the story is painted on, while there is one.
  FilmPicture? picture;

  late final _waits = _Waits(() => _story);

  final _moving = <int, _Moving>{};
  int _last = 0;

  bool get open => _open;

  /// How long the screen runs, for who plays a film on it.
  Duration get screen => _screen;

  /// The end of the next frame of the screen.
  Future<void> get painted => _painted.future;

  void openFilm() {
    assert(!_open, "There is one film at a time");
    _open = true;
    hold();
  }

  void closeFilm() {
    _open = false;
    _holds = false;
    forget();
  }

  /// After this whatever still moves is not of the story.
  void hold() {
    _holds = true;
    for (final one in _moving.values) {
      _leaveStory(one);
    }
  }

  void release() => _holds = false;

  void _leaveStory(_Moving one) {
    if (!one.story) return;
    one
      ..story = false
      ..ahead += _story - _screen;
  }

  /// Does something that belongs to the story. What waits because of it waits on
  /// the clock of the story.
  T within<T>(T Function() act) =>
      Zone.current.fork(specification: _waits.zone).run(act);

  /// Forgets what a story that is over still waits for.
  void forget() => _waits.clear();

  /// Lets the story go on for [time], without showing it yet.
  Future<void> step(Duration time) => within(() async {
    assert(_open && !_steps, "A step is not over yet");
    _steps = true;
    try {
      _story += time;
      await _settled();
      handleBeginFrame(null);
      // The engine lets everything that waits go on between these two.
      await _settled();
      handleDrawFrame();
      await _settled();
    } finally {
      _steps = false;
    }
  });

  Future<void> _settled() async {
    do {
      for (var turn = 0; turn < 12; turn++) {
        await null;
      }
    } while (_waits.endNext());
  }

  late final _pointers = _Pointers(ofStory: () => _steps);

  @override
  PointerRouter get pointerRouter => _pointers;

  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    if (!_steps && rawTimeStamp != null) {
      final passed = rawTimeStamp - (_shown ?? rawTimeStamp);
      _shown = rawTimeStamp;
      _screen += passed;
      if (!_open) _story += passed * (1 / timeDilation);
    }
    super.handleBeginFrame(rawTimeStamp);
  }

  @override
  void handleDrawFrame() {
    super.handleDrawFrame();
    if (_steps) return;
    final painted = _painted;
    _painted = Completer();
    painted.complete();
  }

  @override
  void drawFrame() {
    if (!_steps) {
      picture?.show();
      return super.drawFrame();
    }
    // Everything of a frame, but without painting what nobody would see.
    if (rootElement case final root?) buildOwner!.buildScope(root);
    rootPipelineOwner
      ..flushLayout()
      ..flushCompositingBits();
    picture?.leave();
    rootPipelineOwner.flushPaint();
    buildOwner!.finalizeTree();
  }

  @override
  Duration get currentFrameTimeStamp =>
      _running == null ? _story : _timeOf(_running!);

  Duration _timeOf(_Moving one) => (one.story ? _story : _screen) + one.ahead;

  @override
  int scheduleFrameCallback(
    FrameCallback callback, {
    bool rescheduling = false,
    bool scheduleNewFrame = true,
  }) {
    // Whatever goes on from a frame keeps the clock it has.
    final one = _running ?? _Moving();
    if (_running == null && _holds) _leaveStory(one);
    final id = ++_last;
    _moving[id] = one;
    void wait({required bool again}) {
      one.waits[id] = super.scheduleFrameCallback(
        (_) {
          // What asks for no frame of its own, such as a tooltip that follows
          // what it is about, wants to know of every one.
          final every = !scheduleNewFrame;
          if (_open && !every && one.story != _steps) return wait(again: true);
          one.waits.remove(id);
          _moving.remove(id);
          final before = _running;
          _running = one;
          try {
            callback(_timeOf(one));
          } finally {
            _running = before;
          }
        },
        rescheduling: rescheduling || again,
        scheduleNewFrame: scheduleNewFrame && !again,
      );
      // The screen has to come back for what is its own.
      if (again && _steps) scheduleFrame();
    }

    wait(again: false);
    return id;
  }

  @override
  void cancelFrameCallbackWithId(int id) {
    final waiting = _moving.remove(id)?.waits.remove(id);
    if (waiting != null) super.cancelFrameCallbackWithId(waiting);
  }
}

/// One thing that moves, for as long as it asks for the next frame in each.
class _Moving {
  bool story = true;

  /// How far it is ahead of its clock, since it began on another one.
  Duration ahead = Duration.zero;

  /// What it waits for, by the number it was given for that.
  final waits = <int, int>{};
}

/// Hides from a story where the pointer is outside of its buttons. Otherwise the
/// typewriter looks at a person who goes through the film, and never twice in
/// the same way.
class _Pointers extends PointerRouter {
  _Pointers({required this.ofStory});

  final bool Function() ofStory;
  final _hidden = <PointerRoute>{};

  @override
  void addGlobalRoute(PointerRoute route, [Matrix4? transform]) =>
      ofStory() ? _hidden.add(route) : super.addGlobalRoute(route, transform);

  @override
  void removeGlobalRoute(PointerRoute route) {
    if (!_hidden.remove(route)) super.removeGlobalRoute(route);
  }
}

/// Every wait of a story, which ends when its own clock gets there.
class _Waits {
  _Waits(this._now);

  final Duration Function() _now;
  final _all = <_Wait>[];

  late final zone = ZoneSpecification(
    createTimer: (self, parent, zone, time, end) =>
        _add(time, (_) => zone.runGuarded(end)),
    createPeriodicTimer: (self, parent, zone, time, end) =>
        _add(time, (timer) => zone.runUnaryGuarded(end, timer), every: time),
  );

  Timer _add(Duration time, void Function(Timer timer) end, {Duration? every}) {
    final wait = _Wait(
      _now() + (time.isNegative ? Duration.zero : time),
      end,
      every: every,
      cancels: _all.remove,
    );
    _all.add(wait);
    return wait;
  }

  /// Ends the wait that is over the longest. Tells whether there was one.
  bool endNext() {
    _Wait? next;
    for (final wait in _all) {
      if (wait.until > _now()) continue;
      if (next == null || wait.until < next.until) next = wait;
    }
    next?.end();
    return next != null;
  }

  void clear() {
    for (final wait in [..._all]) {
      wait.cancel();
    }
  }
}

class _Wait implements Timer {
  _Wait(this.until, this._end, {required this.every, required this._cancels});

  Duration until;
  final void Function(Timer timer) _end;
  final Duration? every;
  final void Function(_Wait wait) _cancels;

  @override
  int tick = 0;

  @override
  bool isActive = true;

  void end() {
    tick++;
    switch (every) {
      // One without any time between would never let the story go on.
      case final every? when every > Duration.zero:
        until += every;
      case _:
        cancel();
    }
    _end(this);
  }

  @override
  void cancel() {
    if (!isActive) return;
    isActive = false;
    _cancels(this);
  }
}

/// Holds what a story paints. It can leave the screen, and then nothing in it is
/// painted before it comes back. Flutter cannot leave out the painting itself:
/// it has to know what became of everything that asked for it.
class FilmPicture extends RenderRepaintBoundary {
  bool _left = false;

  void leave() {
    _left = true;
    layer?.remove();
  }

  void show() {
    if (!_left) return;
    _left = false;
    if (attached) parent?.markNeedsPaint();
  }
}

/// The app of Widgetbook, whose stories can be films.
class FilmBinding extends WidgetsFlutterBinding with FilmTime {
  static void ensureInitialized() {
    if (BindingBase.debugBindingType() == null) FilmBinding();
  }
}
