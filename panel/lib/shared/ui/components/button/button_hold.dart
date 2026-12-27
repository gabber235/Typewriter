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
  const ButtonHold.light(this.outcome)
    : time = const Duration(milliseconds: 1200);

  /// Takes something from someone else, such as their access.
  const ButtonHold.heavy(this.outcome)
    : time = const Duration(milliseconds: 1800);

  /// Destroys what nobody can bring back.
  const ButtonHold.permanent(this.outcome)
    : time = const Duration(milliseconds: 2600);

  /// What happens then, such as "Ada loses access straight away."
  final String outcome;
  final Duration time;

  /// What a person has to do for the action called [label].
  static String ask(String label) => label.isEmpty
      ? "Hold"
      : "Hold to ${label.characters.first.toLowerCase()}"
            "${label.characters.skip(1).string}";
}

/// How far a person has held a button.
///
/// Letting go runs the time back as fast as it went, so a slip of the finger
/// costs little and holding again goes on from there.
final class HoldClock {
  HoldClock._(this.progress);

  final AnimationController progress;
  bool _gripped = false;
  Set<PhysicalKeyboardKey> _keys = const {};

  /// Whether the button is being held and has not acted yet.
  bool get gripped => _gripped;

  /// Whether keys hold the button, also after it acted. Their repeats must not
  /// begin the next hold.
  bool get heldByKeys => _keys.isNotEmpty;

  void grip() {
    _gripped = true;
    progress.forward();
  }

  /// Holds for as long as the keys that are down now stay down. Returns false
  /// without any, such as when a phone's keyboard sent the press.
  bool gripKeys() {
    _keys = {...HardwareKeyboard.instance.physicalKeysPressed};
    if (_keys.isEmpty) return false;
    grip();
    return true;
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
    duration: hold?.time ?? Duration.zero,
    // Without motion a person still has to hold for as long.
    animationBehavior: AnimationBehavior.preserve,
  );
  final clock = useMemoized(() => HoldClock._(progress), [progress]);
  final held = useRef(onHeld)..value = onHeld;
  final letGo = useRef(onLetGo)..value = onLetGo;
  useEffect(() {
    void finish(AnimationStatus status) {
      if (status != AnimationStatus.completed || !clock._gripped) return;
      clock._gripped = false;
      progress.value = 0;
      held.value();
    }

    bool follow(KeyEvent event) {
      if (event is KeyUpEvent && clock._keys.contains(event.physicalKey)) {
        clock._keys = const {};
        letGo.value();
      }
      return false;
    }

    progress.addStatusListener(finish);
    HardwareKeyboard.instance.addHandler(follow);
    return () {
      progress.removeStatusListener(finish);
      HardwareKeyboard.instance.removeHandler(follow);
    };
  }, [clock]);
  // Another window may take the release of the key or the pointer.
  useOnAppLifecycleStateChange((_, state) {
    if (state == AppLifecycleState.resumed) return;
    clock._keys = const {};
    letGo.value();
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
/// The words fill along with the button, which a finger covers.
class HoldHint extends HookWidget {
  const HoldHint({
    required this.hold,
    required this.label,
    required this.color,
    required this.progress,
    required this.shown,
    required this.child,
    super.key,
  });

  final ButtonHold hold;
  final String label;
  final Color color;
  final Animation<double> progress;
  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final portal = useMemoized(OverlayPortalController.new);
    final arrival = useButtonCardArrival();
    useEffect(() {
      // Showing a portal rebuilds the overlay, which may not happen mid build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (shown) {
          portal.show();
          arrival.forward();
        } else if (portal.isShowing) {
          arrival.reverse().whenComplete(() {
            if (context.mounted && arrival.isDismissed) portal.hide();
          });
        }
      });
      return null;
    }, [shown]);

    return OverlayPortal.overlayChildLayoutBuilder(
      controller: portal,
      overlayChildBuilder: (context, layout) => IgnorePointer(
        // The button itself tells a screen reader the same.
        child: ExcludeSemantics(
          child: ButtonCard(
            layout: layout,
            arrival: arrival,
            child: _HoldWords(
              ask: ButtonHold.ask(label),
              outcome: hold.outcome,
              color: color,
              progress: progress,
            ),
          ),
        ),
      ),
      child: child,
    );
  }
}

class _HoldWords extends StatelessWidget {
  const _HoldWords({
    required this.ask,
    required this.outcome,
    required this.color,
    required this.progress,
  });

  final String ask;
  final String outcome;
  final Color color;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = Theme.of(context).textTheme;
    final filled = color.readableOn(colors.surfaceEmphasized);
    final style = texts.labelLarge!.copyWith(color: colors.contentPrimary);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.space3,
        vertical: context.spacing.space2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space1,
        children: [
          AnimatedBuilder(
            animation: progress,
            builder: (context, _) {
              final letters = ask.characters;
              final done = (letters.length * progress.value).ceil();
              return Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: letters.take(done).string,
                      style: TextStyle(color: filled),
                    ),
                    TextSpan(text: letters.skip(done).string),
                  ],
                ),
                style: style,
              );
            },
          ),
          Text(
            outcome,
            style: texts.bodySmall!.copyWith(color: colors.contentSecondary),
          ),
        ],
      ),
    );
  }
}
