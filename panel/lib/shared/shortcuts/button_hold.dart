import "package:typewriter_panel/typewriter_panel.dart";

/// Makes a button act only once a person held it down for a while, instead
/// of asking "Are you sure?" afterwards.
///
/// Holding is the question and the answer at once: the [outcome] stands at the
/// button before and while a person holds it, and letting go is no.
@immutable
final class ButtonHold {
  /// Costs little, such as what undo brings back or a draft of the person who
  /// holds.
  const ButtonHold.light(this.outcome, {this.about, this.onStart})
    : weight = HoldWeight.light;

  /// Takes something from someone else, such as their access.
  const ButtonHold.heavy(this.outcome, {this.about, this.onStart})
    : weight = HoldWeight.heavy;

  /// Destroys what nobody can bring back.
  const ButtonHold.permanent(this.outcome, {this.about, this.onStart})
    : weight = HoldWeight.permanent;

  /// What happens then, such as "Ada loses access straight away."
  final String outcome;

  /// What the button is about when it does not stand beside it, such as the
  /// name of a card or "3 items".
  final String? about;

  /// Gets ready what takes time, as a person begins to hold. They may still let
  /// go, so this changes nothing.
  final VoidCallback? onStart;
  final HoldWeight weight;

  /// What a person says yes to by holding. When it changes, they have to read
  /// it again.
  Object get question => (about, outcome, weight);

  /// What a person has to do for the action called [label], or has to keep doing
  /// once they [slipped] and let go too soon.
  String ask(String label, {bool slipped = false}) => [
    if (slipped) "Keep holding" else "Hold",
    if (label.isNotEmpty)
      "to ${label.characters.first.toLowerCase()}"
          "${label.characters.skip(1).string}",
    ?about,
  ].join(" ");

  /// The same for who hears it.
  String spoken(String label) =>
      [ask(label), if (outcome.isNotEmpty) outcome].join(". ");
}

/// How much is lost, which a person feels in the button before it is.
enum HoldWeight {
  /// One quick sweep, barely longer than a click.
  light(time: Duration(milliseconds: 450), sink: 0.5, squeeze: 0.02),

  /// The button gives way slowly and shivers just before it lets go.
  heavy(time: Duration(milliseconds: 1400), sink: 1.5, squeeze: 0.04),

  /// Three locks to break. Each one slams shut, and the button shakes harder
  /// towards the end.
  permanent(
    time: Duration(milliseconds: 3400),
    letsGo: Duration(milliseconds: 1000),
    sink: 3,
    squeeze: 0.07,
  );

  const HoldWeight({
    required this.time,
    required this.sink,
    required this.squeeze,
    Duration? letsGo,
  }) : letsGo = letsGo ?? time;

  final Duration time;

  /// How long a full hold takes to run back. A slip of the finger costs little,
  /// but not where everything is lost.
  final Duration letsGo;

  /// How far the button is pushed in at the end, and how much it shrinks.
  final double sink;
  final double squeeze;

  /// How many times something slams shut on the way.
  int get locks => this == permanent ? 3 : 1;

  /// The part of the time for one lock after which it has slammed shut.
  static const _slam = 0.8;

  /// How much of the button is full once this share of the time has [passed].
  /// Something always shows at once.
  double filled(double passed) {
    switch (this) {
      case light:
        return Curves.easeOut.transform(passed);
      case heavy:
        return lerpDouble(passed, Curves.easeOutCubic.transform(passed), 0.35)!;
      case permanent:
        final lock = min(locks - 1, (passed * locks).floor());
        final along = min(1.0, (passed * locks - lock) / _slam);
        return (lock + 0.35 * along + 0.65 * pow(along, 4)) / locks;
    }
  }

  /// How far the button is off to the side at that moment.
  double shake(double passed) {
    final seconds = passed * time.inMilliseconds / 1000;
    switch (this) {
      case light:
        return 0;
      case heavy:
        final along = (passed - 0.84) / 0.14;
        if (along <= 0 || along >= 1) return 0;
        return sin(along * pi * 6) * sin(along * pi) * 2.5;
      case permanent:
        final shut = shutAt(passed);
        final since = sinceShut(passed) ?? 1;
        final jolt =
            sin(since * 2 * pi * 12) * exp(-since * 14) * (2.5 + 1.5 * shut);
        final rumble = sin(seconds * 2 * pi * 15) * 1.1 * passed * passed;
        return jolt + rumble;
    }
  }

  /// How many seconds ago the last lock slammed shut, or null before the first.
  double? sinceShut(double passed) => switch (shutAt(passed)) {
    0 => null,
    final shut =>
      (passed - (shut - 1 + _slam) / locks) * time.inMilliseconds / 1000,
  };

  /// How many locks have slammed shut by then.
  int shutAt(double passed) =>
      this == permanent ? min(locks, (passed * locks + 1 - _slam).floor()) : 0;
}

/// How far a person has held a button.
///
/// Letting go runs the time back, so holding again soon goes on from there.
final class HoldClock {
  HoldClock(TickerProvider vsync)
    : progress = AnimationController(
        vsync: vsync,
        // Without motion a person still has to hold for as long.
        animationBehavior: AnimationBehavior.preserve,
      ) {
    progress
      ..addStatusListener(_finish)
      ..addListener(_feel);
    // Another window may take the release of the key or the pointer.
    _window = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.resumed) return;
        _forgetKeys();
        onLetGo();
      },
    );
  }

  final AnimationController progress;
  late final AppLifecycleListener _window;
  ButtonHold? _hold;
  bool _gripped = false;
  HeldPress? _keys;
  int _shut = 0;

  /// Runs each time a person held long enough.
  VoidCallback onHeld = () {};

  /// Runs each time a lock slams shut on the way.
  VoidCallback onLock = () {};

  /// Runs whenever a hold by keys ends.
  VoidCallback onLetGo = () {};

  ButtonHold? get hold => _hold;
  set hold(ButtonHold? value) {
    _hold = value;
    progress
      ..duration = value?.weight.time ?? Duration.zero
      ..reverseDuration = value?.weight.letsGo;
  }

  /// Whether the button is being held and has not acted yet.
  bool get gripped => _gripped;

  /// Whether keys hold the button, also after it acted.
  bool get heldByKeys => _keys != null;

  void grip() {
    _gripped = true;
    _hold?.onStart?.call();
    progress.forward();
  }

  /// Holds for as long as the keys that are down now stay down. Returns false
  /// without any, such as when a phone's keyboard sent the press.
  bool gripKeys() {
    _forgetKeys();
    _keys = HeldPress.now(
      onReleased: () {
        _forgetKeys();
        onLetGo();
      },
    );
    if (_keys == null) return false;
    grip();
    return true;
  }

  void _forgetKeys() {
    _keys?.dispose();
    _keys = null;
  }

  void letGo() {
    _gripped = false;
    progress.reverse();
  }

  void _finish(AnimationStatus status) {
    if (status != AnimationStatus.completed || !_gripped) return;
    _gripped = false;
    progress.value = 0;
    _keys?.spend();
    onHeld();
  }

  void _feel() {
    final now = _hold?.weight.shutAt(progress.value) ?? 0;
    if (now > _shut && _gripped) onLock();
    _shut = now;
  }

  void dispose() {
    _forgetKeys();
    _window.dispose();
    progress.dispose();
  }
}
