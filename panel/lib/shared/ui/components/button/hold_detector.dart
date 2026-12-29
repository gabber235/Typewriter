import "package:typewriter_panel/typewriter_panel.dart";

/// A clock that calls [onHeld] each time a person held [hold] long enough, and
/// [onLetGo] whenever a hold by keys ends.
HoldClock useHoldClock(
  ButtonHold? hold, {
  required VoidCallback onHeld,
  required VoidCallback onLetGo,
}) {
  final vsync = useSingleTickerProvider();
  final clock = useMemoized(() => HoldClock(vsync), [vsync]);
  useEffect(() => clock.dispose, [clock]);
  return clock
    ..hold = hold
    ..onHeld = onHeld
    ..onLetGo = onLetGo
    ..onLock = () {
      if (usesTouch) unawaited(HapticFeedback.heavyImpact());
    };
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
