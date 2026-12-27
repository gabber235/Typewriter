import "package:flutter/physics.dart";
import "package:typewriter_panel/typewriter_panel.dart";

export "button_face.dart";
export "button_failure.dart";
export "button_label.dart";
export "button_palette.dart";
export "button_wave.dart";

/// How much room a [Button] takes.
enum ButtonSize {
  /// Inside rows, headers and other dense places.
  small(height: 28, radius: 8, text: 13, icon: 16, side: 10, gap: 6),

  /// Everywhere else.
  medium(height: 36, radius: 10, text: 14, icon: 18, side: 14, gap: 8),

  /// The single action a page is about.
  large(height: 48, radius: 14, text: 16, icon: 22, side: 20, gap: 10);

  const ButtonSize({
    required this.height,
    required this.radius,
    required this.text,
    required this.icon,
    required this.side,
    required this.gap,
  });

  final double height;
  final double radius;
  final double text;
  final double icon;
  final double side;
  final double gap;
}

/// The one button of the panel.
///
/// [strength], [size] and [color] choose its look; every other color follows
/// from these, readable in both themes. Without a [color], a solid button takes
/// the brand and any other the color of text.
///
/// The button runs an asynchronous [onPressed] once at a time. While it runs
/// the button stays pressed in and its icon leaps while a wave runs through
/// its letters, saying [busyLabel] when given. It then says [doneLabel] for a moment, or shakes and tells beside
/// itself what went wrong.
class Button extends HookWidget {
  const Button({
    required this.label,
    required this.onPressed,
    this.icon,
    this.strength = ButtonStrength.soft,
    this.size = ButtonSize.medium,
    this.color,
    this.busyLabel,
    this.doneLabel,
    this.command,
    super.key,
  }) : iconOnly = false;

  /// A square button that shows only [icon] and says [label] in a tooltip.
  const Button.icon({
    required this.label,
    required IconData this.icon,
    required this.onPressed,
    this.strength = ButtonStrength.plain,
    this.size = ButtonSize.medium,
    this.color,
    super.key,
  }) : iconOnly = true,
       busyLabel = null,
       doneLabel = null,
       command = null;

  final String label;
  final IconData? icon;
  final bool iconOnly;
  final ButtonStrength strength;
  final ButtonSize size;
  final Color? color;

  /// What the button says while its action runs, such as "Creating".
  final String? busyLabel;

  /// What the button says for a moment once its action succeeded, such as
  /// "Copied".
  final String? doneLabel;

  /// The command that does the same, whose keys the button shows.
  final Command? command;

  /// The action, or null while it is unavailable.
  final FutureOr<void> Function()? onPressed;

  static const _failureShows = Duration(seconds: 2);
  static const _doneShows = Duration(milliseconds: 1300);

  /// An action that ends sooner never shows that it was busy.
  static const _busyAfter = Duration(milliseconds: 120);

  /// A quick tap still sinks all the way.
  static const _shortestPress = Duration(milliseconds: 80);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final hover = _useSpring(still: still);
    final press = _useSpring(still: still);
    final failure = _useSpring(still: still);
    final glow = _useSpring(still: still);
    final ink = useAnimationController(
      duration: const Duration(milliseconds: 220),
    );
    final drain = useAnimationController(
      duration: const Duration(milliseconds: 160),
    );
    final jam = useAnimationController(
      duration: const Duration(milliseconds: 320),
    );

    final hovered = useState(false);
    final focused = useState(false);
    final down = useState(false);
    final busy = useState(false);
    final done = useState(false);
    final fault = useState<ButtonFault?>(null);
    final pointer = useValueNotifier(Offset.zero);
    final pressedAt = useRef(Offset.zero);
    final running = useState(false);

    final available = onPressed != null;
    // Running and not busy, which comes later: the button may not rise between.
    final held = down.value || running.value;
    useEffect(() {
      hover.to(available && (hovered.value || focused.value) ? 1 : 0);
      return null;
    }, [available, hovered.value, focused.value]);
    // Only a button that can be pressed right now lights up.
    final lit = available && hovered.value && !held;
    useEffect(() {
      glow.to(lit ? 1 : 0, stiffness: 1600, damping: 80);
      return null;
    }, [lit]);
    useEffect(() {
      // Down without a bounce, like a key that hits its bottom.
      held ? press.to(1, stiffness: 3200, damping: 114) : press.to(0);
      return null;
    }, [held]);
    useEffect(() {
      if (fault.value == null) {
        failure.to(0, stiffness: 900, damping: 60);
        return null;
      }
      if (!still) jam.forward(from: 0);
      failure.to(1, stiffness: 900, damping: 60);
      final calm = Timer(
        _failureShows,
        () => failure.to(0, stiffness: 90, damping: 20),
      );
      return calm.cancel;
    }, [fault.value]);
    useEffect(() {
      if (!done.value) return null;
      final over = Timer(_doneShows, () => done.value = false);
      return over.cancel;
    }, [done.value]);

    void pressAt(Offset place) {
      pressedAt.value = place;
      down.value = true;
      drain.value = 0;
      if (!still) ink.forward(from: 0);
    }

    Future<void> release() async {
      await Future<void>.delayed(_shortestPress);
      if (!context.mounted) return;
      down.value = false;
      if (!running.value) unawaited(drain.forward(from: 0));
    }

    Future<void> run() async {
      final action = onPressed;
      if (action == null || running.value) return;
      running.value = true;
      fault.value = null;
      done.value = false;
      final slow = Timer(_busyAfter, () {
        if (context.mounted) busy.value = true;
      });
      try {
        await action();
        if (context.mounted) done.value = doneLabel != null;
      } on Exception catch (thrown) {
        if (context.mounted) fault.value = ButtonFault(thrown);
      } finally {
        slow.cancel();
        if (context.mounted) {
          running.value = false;
          busy.value = false;
          if (!down.value) unawaited(drain.forward(from: 0));
        }
      }
    }

    final scale = MediaQuery.textScalerOf(context).scale(size.text) / size.text;
    final iconSize = size.icon * clampDouble(scale, 1, 1.6);
    final height = max(size.height, size.text * scale * 1.3 + size.gap * 2);
    final colors = ButtonPalette.of(
      context,
      strength: strength,
      color: color,
      available: available,
    );
    final text = switch ((busy.value, done.value)) {
      (true, _) => busyLabel ?? label,
      (_, true) => doneLabel!,
      _ => label,
    };

    Widget content(ButtonPaint paint) {
      final style = Theme.of(context).textTheme.labelLarge!.technical.copyWith(
        color: paint.content,
        fontSize: size.text,
        height: 1.3,
        leadingDistribution: TextLeadingDistribution.even,
        fontVariations: const [FontVariation("wght", 600)],
      );
      final icon = this.icon;
      if (iconOnly) {
        return SizedBox.square(
          dimension: height,
          child: Center(
            child: ButtonLeap(
              active: busy.value,
              size: iconSize,
              child: Icon(icon, size: iconSize, color: paint.content),
            ),
          ),
        );
      }
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: icon == null ? size.side : (height - iconSize) / 2,
            end: command == null ? size.side : size.side - 4,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Transform.scale(
                  scale: 1 + 0.08 * hover.value - 0.08 * press.value,
                  child: ButtonLeap(
                    active: busy.value,
                    size: iconSize,
                    besideLabel: true,
                    child: Icon(icon, size: iconSize, color: paint.content),
                  ),
                ),
                SizedBox(width: size.gap),
              ],
              Flexible(
                child: ButtonLabel(
                  text: text,
                  style: style,
                  rippling: busy.value,
                  // The icon sets the letters off as it leaps.
                  rippleAfter: icon == null ? 0 : 0.25,
                ),
              ),
              if (command case final command?) ...[
                SizedBox(width: size.gap + 2),
                CommandKeysDisplay(
                  command,
                  size: size.text - 3,
                  style: KeyStyle.outline(
                    foregroundColor: paint.content,
                    borderColor: paint.content.withValues(alpha: 0.35),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final face = ListenableBuilder(
      listenable: Listenable.merge([
        hover.controller,
        press.controller,
        failure.controller,
        glow.controller,
        ink,
        drain,
        jam,
        pointer,
      ]),
      builder: (context, _) {
        final paint = ButtonPaint(
          strength: strength,
          colors: colors,
          radius: size.radius * height / size.height,
          hover: hover.value,
          press: press.value,
          glow: glow.value,
          failure: clampDouble(failure.value, 0, 1),
          pointer: pointer.value,
          pressedAt: pressedAt.value,
          ink: ink.value,
          drain: drain.value,
          focused: focused.value,
        );
        final shake = sin(jam.value * pi * 6) * 6 * (1 - jam.value);
        return Transform.translate(
          offset: Offset(shake, 0),
          child: CustomPaint(
            painter: paint.base,
            child: Transform.translate(
              offset: Offset(0, still ? 0 : paint.travel),
              child: Transform.scale(
                scale: still ? 1 : paint.scale,
                child: CustomPaint(painter: paint.face, child: content(paint)),
              ),
            ),
          ),
        );
      },
    );

    final button = Semantics(
      button: true,
      enabled: available,
      label: busy.value ? "$text, in progress" : text,
      excludeSemantics: true,
      onTap: available ? run : null,
      child: FocusableActionDetector(
        enabled: available,
        mouseCursor: available
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (on) => focused.value = on,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              if (running.value) return null;
              pressAt((context.size ?? Size.zero).center(Offset.zero));
              unawaited(release());
              unawaited(run());
              return null;
            },
          ),
        },
        // Not the highlight of the detector, which ignores a mouse for as long
        // as a touch came last.
        child: MouseRegion(
          onEnter: (event) {
            pointer.value = event.localPosition;
            hovered.value = true;
          },
          onHover: (event) => pointer.value = event.localPosition,
          onExit: (_) => hovered.value = false,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: available && !running.value
                ? (details) => pressAt(details.localPosition)
                : null,
            onTapUp: available && !running.value
                ? (_) {
                    unawaited(release());
                    unawaited(run());
                  }
                : null,
            onTapCancel: available ? release : null,
            child: face,
          ),
        ),
      ),
    );

    return ButtonFailure(
      fault: fault.value,
      reached: hovered.value || focused.value,
      onDismiss: () => fault.value = null,
      child: iconOnly ? Tooltip(message: label, child: button) : button,
    );
  }
}

/// A value that follows its target like a weight on a spring.
final class _Spring {
  const _Spring(this.controller, {required this.still});

  final AnimationController controller;

  /// Whether motion is off, so the value jumps.
  final bool still;

  double get value => controller.value;

  void to(double target, {double stiffness = 1300, double damping = 42}) {
    if (still) {
      controller.value = target;
      return;
    }
    controller.animateWith(
      SpringSimulation(
        SpringDescription(mass: 1, stiffness: stiffness, damping: damping),
        controller.value,
        target,
        controller.velocity,
        snapToEnd: true,
      ),
    );
  }
}

_Spring _useSpring({required bool still}) => _Spring(
  useAnimationController(
    lowerBound: double.negativeInfinity,
    upperBound: double.infinity,
    initialValue: 0,
  ),
  still: still,
);
