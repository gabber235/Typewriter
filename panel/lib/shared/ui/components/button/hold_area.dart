import "package:typewriter_panel/typewriter_panel.dart";

/// Something with a face of its own, such as a row in a menu, that acts once a
/// person held it. It fills in place, like a [Button] with a hold.
class HoldArea extends HookWidget {
  const HoldArea({
    required this.hold,
    required this.label,
    required this.color,
    required this.near,
    required this.onHeld,
    required this.child,
    this.onDown,
    this.keys,
    this.elsewhere,
    this.side = CardSide.above,
    this.radius = 6,
    super.key,
  });

  final ButtonHold hold;
  final String label;
  final Color color;

  /// Whether the pointer or the focus is on it, which tells what a hold does.
  final bool near;

  /// Null while it is unavailable.
  final VoidCallback? onHeld;
  final VoidCallback? onDown;

  /// Holds it from the keyboard.
  final HoldKeys? keys;

  /// The same action, held by its keys from another place. It shows here then.
  final ActionHold? elsewhere;
  final CardSide side;
  final double radius;
  final Widget child;

  /// How long the words stay after a press that was too short.
  static const _slipShows = Duration(seconds: 2);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final lingers = useState(false);
    final gripped = useState(false);
    final slipped = useState(false);
    final forget = useRef<Timer?>(null);
    useEffect(
      () =>
          () => forget.value?.cancel(),
      const [],
    );
    useEffect(() {
      if (!near) {
        lingers.value = false;
        return null;
      }
      final linger = Timer(PointingPortal.delay, () => lingers.value = true);
      return linger.cancel;
    }, [near]);

    void teach() {
      slipped.value = true;
      forget.value?.cancel();
      forget.value = Timer(_slipShows, () => slipped.value = false);
    }

    late final HoldClock clock;
    void letGo() {
      if (!clock.gripped) return;
      clock.letGo();
      gripped.value = false;
      teach();
    }

    clock = useHoldClock(
      hold,
      onHeld: () {
        gripped.value = false;
        slipped.value = false;
        lingers.value = false;
        onHeld?.call();
      },
      onLetGo: letGo,
    );
    final available = onHeld != null;
    useEffect(() {
      if (!available) letGo();
      return null;
    }, [available]);
    keys?._press = !available
        ? null
        : () {
            if (clock.heldByKeys) return;
            if (!clock.gripKeys()) return teach();
            forget.value?.cancel();
            gripped.value = true;
          };

    final elsewhere = this.elsewhere;
    final shownHold = elsewhere?.clock.hold ?? hold;
    final progress = elsewhere?.clock.progress ?? clock.progress;
    final held = elsewhere == null ? gripped.value : !elsewhere.slipped;
    return HoldHint(
      hold: shownHold,
      label: label,
      slipped: elsewhere?.slipped ?? slipped.value,
      color: color,
      progress: progress,
      spent: kAlwaysDismissedAnimation,
      // A finger is gone as soon as it learned something, a mouse takes the
      // words along when it leaves.
      shown:
          elsewhere != null ||
          held ||
          near && lingers.value ||
          slipped.value && (near || usesTouch),
      side: side,
      child: HoldDetector(
        onHold: !available
            ? null
            : (_) {
                onDown?.call();
                forget.value?.cancel();
                clock.grip();
                gripped.value = true;
              },
        onLetGo: letGo,
        child: AnimatedBuilder(
          animation: progress,
          builder: (context, child) {
            final passed = progress.value;
            return Transform.translate(
              offset: Offset(
                still || !held ? 0 : shownHold.weight.shake(passed),
                0,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: Stack(
                  children: [
                    child!,
                    Positioned.fill(
                      child: IgnorePointer(
                        child: FractionallySizedBox(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: shownHold.weight.filled(passed),
                          child: ColoredBox(
                            color: color.withValues(alpha: 0.32),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
          child: child,
        ),
      ),
    );
  }
}

/// Holds a [HoldArea] for as long as the keys that are down now stay down.
final class HoldKeys {
  VoidCallback? _press;

  /// Does nothing while the area is unavailable.
  void press() => _press?.call();
}
