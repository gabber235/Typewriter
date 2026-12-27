import "package:typewriter_panel/typewriter_panel.dart";

/// Makes a [Button] act only once a person held it down for a while, instead
/// of asking "Are you sure?" afterwards.
///
/// For what cannot be undone. Holding is the question and the answer at once:
/// the [outcome] stands at the button before and while a person holds it, and
/// letting go is no.
@immutable
final class ButtonHold {
  /// Loses a little work of the person who holds, such as a draft.
  const ButtonHold.light(this.outcome) : weight = HoldWeight.light;

  /// Takes something from someone else, such as their access.
  const ButtonHold.heavy(this.outcome) : weight = HoldWeight.heavy;

  /// Destroys what nobody can bring back.
  const ButtonHold.permanent(this.outcome) : weight = HoldWeight.permanent;

  /// What happens then, such as "Ada loses access straight away."
  final String outcome;
  final HoldWeight weight;

  /// What a person has to do for the action called [label].
  static String ask(String label) => label.isEmpty
      ? "Hold"
      : "Hold to ${label.characters.first.toLowerCase()}"
            "${label.characters.skip(1).string}";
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
        final since = shut == 0
            ? 1.0
            : seconds - (shut - 1 + _slam) / locks * time.inMilliseconds / 1000;
        final jolt =
            sin(since * 2 * pi * 12) * exp(-since * 14) * (2.5 + 1.5 * shut);
        final rumble = sin(seconds * 2 * pi * 15) * 1.1 * passed * passed;
        return jolt + rumble;
    }
  }

  /// How many locks have slammed shut by then.
  int shutAt(double passed) =>
      this == permanent ? min(locks, (passed * locks + 1 - _slam).floor()) : 0;
}

/// How far a person has held a button.
///
/// Letting go runs the time back, so holding again soon goes on from there.
final class HoldClock {
  HoldClock._(this.progress);

  final AnimationController progress;
  bool _gripped = false;
  HeldPress? _keys;
  VoidCallback _onReleased = () {};

  /// Whether the button is being held and has not acted yet.
  bool get gripped => _gripped;

  /// Whether keys hold the button, also after it acted. Their repeats must not
  /// begin the next hold.
  bool get heldByKeys => _keys != null;

  void grip() {
    _gripped = true;
    progress.forward();
  }

  /// Holds for as long as the keys that are down now stay down. Returns false
  /// without any, such as when a phone's keyboard sent the press.
  bool gripKeys() {
    _forgetKeys();
    _keys = HeldPress.now(
      onReleased: () {
        _forgetKeys();
        _onReleased();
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
}

/// A clock that calls [onHeld] each time a person held [hold] long enough, and
/// [onLetGo] whenever a hold by keys ends.
HoldClock useHoldClock(
  ButtonHold? hold, {
  required VoidCallback onHeld,
  required VoidCallback onLetGo,
}) {
  final progress = useAnimationController(
    duration: hold?.weight.time ?? Duration.zero,
    reverseDuration: hold?.weight.letsGo,
    // Without motion a person still has to hold for as long.
    animationBehavior: AnimationBehavior.preserve,
  );
  final clock = useMemoized(() => HoldClock._(progress), [progress]);
  final held = useRef(onHeld)..value = onHeld;
  clock._onReleased = onLetGo;
  useEffect(() {
    void finish(AnimationStatus status) {
      if (status != AnimationStatus.completed || !clock._gripped) return;
      clock._gripped = false;
      progress.value = 0;
      held.value();
    }

    var shut = 0;
    void feel() {
      final now = hold?.weight.shutAt(progress.value) ?? 0;
      if (now > shut && clock._gripped && usesTouch) {
        unawaited(HapticFeedback.heavyImpact());
      }
      shut = now;
    }

    progress
      ..addStatusListener(finish)
      ..addListener(feel);
    return () {
      progress
        ..removeListener(feel)
        ..removeStatusListener(finish);
      clock._forgetKeys();
    };
  }, [clock, hold?.weight]);
  // Another window may take the release of the key or the pointer.
  useOnAppLifecycleStateChange((_, state) {
    if (state == AppLifecycleState.resumed) return;
    clock._forgetKeys();
    onLetGo();
  });
  return clock;
}

/// Reports how long a pointer holds [child].
///
/// Takes the press for itself almost at once. A list or a row around it, which
/// also waits for a long press or a drag, would otherwise end the hold.
class HoldDetector extends StatelessWidget {
  const HoldDetector({
    required this.onHold,
    required this.onLetGo,
    required this.child,
    super.key,
  });

  final ValueChanged<Offset>? onHold;

  /// The pointer went up, left [child], or turned out to scroll.
  final VoidCallback onLetGo;
  final Widget child;

  static const _claimAfter = Duration(milliseconds: 120);

  /// How far a pointer may slip off before that means no.
  static const _slip = 12.0;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    gestures: {
      if (onHold case final onHold?) ...{
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(duration: _claimAfter),
              (recognizer) => recognizer
                ..onLongPressDown = ((details) => onHold(details.localPosition))
                ..onLongPressMoveUpdate = (details) {
                  final area = Offset.zero & (context.size ?? Size.zero);
                  if (!area.inflate(_slip).contains(details.localPosition)) {
                    onLetGo();
                  }
                }
                ..onLongPressEnd = ((_) => onLetGo())
                ..onLongPressCancel = onLetGo,
            ),
        // A press that was too short may not select the row around the button.
        TapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              TapGestureRecognizer.new,
              (recognizer) => recognizer.onTap = () {},
            ),
      },
    },
    child: child,
  );
}

/// Says at a [Button] what holding it does, for as long as [shown].
///
/// The words fill along with the button, which a finger covers. They never
/// move, however hard the button shakes: this is what a person reads.
class HoldHint extends StatelessWidget {
  const HoldHint({
    required this.hold,
    required this.label,
    required this.color,
    required this.progress,
    required this.spent,
    required this.shown,
    required this.child,
    this.side = CardSide.above,
    super.key,
  });

  final ButtonHold hold;
  final String label;
  final Color color;
  final Animation<double> progress;

  /// Above zero just after the button acted. The words stay full as they leave.
  final Animation<double> spent;
  final bool shown;
  final CardSide side;
  final Widget child;

  @override
  Widget build(BuildContext context) => PointingPortal(
    shown: shown,
    side: side,
    card: AnimatedBuilder(
      animation: Listenable.merge([progress, spent]),
      builder: (context, _) => _HoldWords(
        hold: hold,
        label: label,
        color: color,
        filled: spent.value > 0 ? 1 : hold.weight.filled(progress.value),
      ),
    ),
    child: child,
  );
}

class _HoldWords extends StatelessWidget {
  const _HoldWords({
    required this.hold,
    required this.label,
    required this.color,
    required this.filled,
  });

  final ButtonHold hold;
  final String label;
  final Color color;
  final double filled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = Theme.of(context).textTheme;
    final ink = color.readableOn(colors.surfaceEmphasized);
    return Padding(
      padding: EdgeInsets.all(context.spacing.space3),
      child: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SweptText(
              ButtonHold.ask(label),
              style: texts.labelLarge!,
              from: colors.contentPrimary,
              to: ink,
              filled: filled,
            ),
            SizedBox(height: context.spacing.space1),
            // What is lost gets clearer the closer it comes.
            _SweptText(
              hold.outcome,
              style: texts.bodySmall!,
              from: colors.contentSecondary,
              to: colors.contentPrimary,
              filled: filled,
            ),
            SizedBox(height: context.spacing.space3),
            CustomPaint(
              size: const Size.fromHeight(4),
              painter: _LocksPainter(
                locks: hold.weight.locks,
                filled: filled,
                color: ink,
                rail: colors.contentPrimary.withValues(alpha: 0.14),
                direction: Directionality.of(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A text that takes on another color from its start. Only the color changes,
/// so no letter ever moves.
class _SweptText extends StatelessWidget {
  const _SweptText(
    this.text, {
    required this.style,
    required this.from,
    required this.to,
    required this.filled,
  });

  final String text;
  final TextStyle style;
  final Color from;
  final Color to;
  final double filled;

  /// How soft the edge between the two colors is.
  static const _edge = 0.08;

  @override
  Widget build(BuildContext context) {
    final front = filled * (1 + _edge);
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (area) => LinearGradient(
        begin: AlignmentDirectional.centerStart,
        end: AlignmentDirectional.centerEnd,
        colors: [to, from],
        stops: [clampDouble(front - _edge, 0, 1), clampDouble(front, 0, 1)],
      ).createShader(area, textDirection: Directionality.of(context)),
      child: Text(text, style: style.copyWith(color: from)),
    );
  }
}

/// How long there is to go: one bar for each lock that has to break, which
/// tells how heavy the button is before a person holds it.
final class _LocksPainter extends CustomPainter {
  const _LocksPainter({
    required this.locks,
    required this.filled,
    required this.color,
    required this.rail,
    required this.direction,
  });

  final int locks;
  final double filled;
  final Color color;
  final Color rail;
  final TextDirection direction;

  static const _gap = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (direction == TextDirection.rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final width = (size.width - _gap * (locks - 1)) / locks;
    for (var lock = 0; lock < locks; lock++) {
      final bar = RRect.fromRectAndRadius(
        Rect.fromLTWH(lock * (width + _gap), 0, width, size.height),
        Radius.circular(size.height / 2),
      );
      canvas
        ..drawRRect(bar, Paint()..color = rail)
        ..save()
        ..clipRRect(bar)
        ..drawRect(
          Rect.fromLTWH(
            bar.left,
            0,
            width * clampDouble(filled * locks - lock, 0, 1),
            size.height,
          ),
          Paint()..color = color,
        )
        ..restore();
    }
  }

  @override
  bool shouldRepaint(_LocksPainter old) =>
      old.filled != filled || old.color != color || old.locks != locks;
}
