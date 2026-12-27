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
/// its letters, saying [busyLabel] when given. It then says [doneLabel] for a
/// moment, or shakes and tells beside itself what went wrong. While a dialog
/// that the action opened covers the button, it waits quietly.
class Button extends HookWidget {
  const Button({
    required this.label,
    required this.onPressed,
    this.icon,
    this.trailing,
    this.strength = ButtonStrength.soft,
    this.size = ButtonSize.medium,
    this.color,
    this.tooltip,
    this.hint,
    this.busyLabel,
    this.doneLabel,
    this.command,
    this.selected,
    this.working = false,
    this.autofocus = false,
    this.focusNode,
    this.controller,
    this.states,
    super.key,
  }) : iconOnly = false;

  /// A square button that shows only [icon] and says [label] in a tooltip.
  const Button.icon({
    required this.label,
    required Widget this.icon,
    required this.onPressed,
    this.strength = ButtonStrength.plain,
    this.size = ButtonSize.medium,
    this.color,
    this.tooltip,
    this.hint,
    this.selected,
    this.working = false,
    this.autofocus = false,
    this.focusNode,
    this.controller,
    this.states,
    super.key,
  }) : iconOnly = true,
       trailing = null,
       busyLabel = null,
       doneLabel = null,
       command = null;

  final String label;

  /// Takes its size and color from the button.
  final Widget? icon;

  /// Stands at the far end, such as the arrow of a button that opens a choice.
  /// In a button wider than its content the label then stands at the start,
  /// like the value in a field.
  final Widget? trailing;
  final bool iconOnly;
  final ButtonStrength strength;
  final ButtonSize size;
  final Color? color;

  /// Says more than [label], such as why the button is unavailable. A button
  /// without a visible label shows its label otherwise.
  final String? tooltip;

  /// Tells a screen reader what the look of the button tells everyone else.
  final String? hint;

  /// What the button says while its action runs, such as "Creating".
  final String? busyLabel;

  /// What the button says for a moment once its action succeeded, such as
  /// "Copied".
  final String? doneLabel;

  /// The command that does the same, whose keys the button shows.
  final Command? command;

  /// Whether what the button switches is on, or null when it switches nothing.
  final bool? selected;

  /// Whether the work of this button already runs, begun somewhere else.
  final bool working;
  final bool autofocus;
  final FocusNode? focusNode;

  /// Presses the button from somewhere else.
  final ButtonController? controller;

  /// Learns how a person holds the button, for content that shows it too.
  final WidgetStatesController? states;

  /// The action, or null while it is unavailable.
  final FutureOr<void> Function()? onPressed;

  static const _failureShows = Duration(seconds: 2);
  static const _doneShows = Duration(milliseconds: 1300);

  /// The room a finger needs around a button.
  static const _finger = 44.0;

  static bool get _touches => switch (defaultTargetPlatform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.fuchsia => true,
    _ => false,
  };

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
    final covered = useState(false);
    final watch = useRef<Timer?>(null);
    final rise = useRef<Timer?>(null);
    useEffect(
      () => () {
        watch.value?.cancel();
        rise.value?.cancel();
      },
      const [],
    );

    final available = onPressed != null;
    final idle = !running.value && !working;
    final works = working || (busy.value && !covered.value);
    // Running and not busy, which comes later: the button may not rise between.
    final held = down.value || working || (running.value && !covered.value);
    useEffect(() {
      hover.to(available && (hovered.value || focused.value) ? 1 : 0);
      return null;
    }, [available, hovered.value, focused.value]);
    useEffect(() {
      final states = this.states;
      if (states == null) return null;
      <WidgetState, bool>{
        WidgetState.disabled: !available,
        WidgetState.hovered: available && hovered.value,
        WidgetState.focused: available && focused.value,
        WidgetState.pressed: down.value,
      }.forEach(states.update);
      return null;
    }, [states, available, hovered.value, focused.value, down.value]);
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
      rise.value?.cancel();
      pressedAt.value = place;
      down.value = true;
      drain.value = 0;
      if (!still) ink.forward(from: 0);
    }

    void release() {
      rise.value?.cancel();
      rise.value = Timer(_shortestPress, () {
        down.value = false;
        if (!running.value) unawaited(drain.forward(from: 0));
      });
    }

    Future<void> run() async {
      final action = onPressed;
      if (action == null || !idle) return;
      running.value = true;
      controller?._ran(true);
      fault.value = null;
      done.value = false;
      watch.value = Timer.periodic(_busyAfter, (_) {
        if (!context.mounted) return;
        covered.value = _isCovered(context);
        busy.value = true;
      });
      try {
        await action();
        if (context.mounted) done.value = doneLabel != null;
      } on Exception catch (thrown) {
        if (context.mounted) fault.value = ButtonFault(thrown);
      } finally {
        watch.value?.cancel();
        if (context.mounted) {
          running.value = false;
          covered.value = false;
          controller?._ran(false);
          busy.value = false;
          if (!down.value) unawaited(drain.forward(from: 0));
        }
      }
    }

    void pressCenter() {
      if (!idle || !context.mounted) return;
      pressAt((context.size ?? Size.zero).center(Offset.zero));
      release();
      unawaited(run());
    }

    controller?._press = available ? pressCenter : null;

    final scale = MediaQuery.textScalerOf(context).scale(size.text) / size.text;
    final iconSize = size.icon * clampDouble(scale, 1, 1.6);
    final height = max(size.height, size.text * scale * 1.3 + size.gap * 2);
    final shownStrength =
        (selected ?? false) && strength == ButtonStrength.plain
        ? ButtonStrength.soft
        : strength;
    final colors = ButtonPalette.of(
      context,
      strength: shownStrength,
      color: color ?? (selected ?? false ? context.colors.brand : null),
      available: available,
    );
    final text = switch ((works, done.value)) {
      (true, _) => busyLabel ?? label,
      (_, true) => doneLabel!,
      _ => label,
    };

    Widget glyph(ButtonPaint paint, Widget icon) => IconTheme.merge(
      data: IconThemeData(size: iconSize, color: paint.content),
      child: icon,
    );

    Widget content(ButtonPaint paint) {
      final style = Theme.of(context).textTheme.labelLarge!.technical.copyWith(
        color: paint.content,
        fontSize: size.text,
        height: 1.3,
        leadingDistribution: TextLeadingDistribution.even,
        fontVariations: const [FontVariation("wght", 600)],
      );
      final icon = this.icon;
      if (iconOnly && icon != null) {
        return SizedBox.square(
          dimension: height,
          child: Center(
            child: ButtonLeap(
              active: works,
              size: iconSize,
              child: glyph(paint, icon),
            ),
          ),
        );
      }
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: icon == null ? size.side : (height - iconSize) / 2,
            end: command == null && trailing == null
                ? size.side
                : size.side - 4,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: trailing == null
                ? MainAxisAlignment.center
                : MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Transform.scale(
                        scale: 1 + 0.08 * hover.value - 0.08 * press.value,
                        child: ButtonLeap(
                          active: works,
                          size: iconSize,
                          besideLabel: true,
                          child: glyph(paint, icon),
                        ),
                      ),
                      SizedBox(width: size.gap),
                    ],
                    Flexible(
                      child: ButtonLabel(
                        text: text,
                        style: style,
                        rippling: works,
                        // The icon sets the letters off as it leaps.
                        rippleAfter: icon == null ? 0 : 0.25,
                      ),
                    ),
                    if (command case final command?) ...[
                      SizedBox(width: size.gap + 2),
                      CommandKeysDisplay(
                        command,
                        size: max(12, size.text - 3),
                        style: KeyStyle.outline(
                          foregroundColor: paint.content,
                          borderColor: paint.content.withValues(alpha: 0.35),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailing case final trailing?)
                Padding(
                  padding: EdgeInsetsDirectional.only(start: size.gap / 2),
                  child: glyph(paint, trailing),
                ),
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
          strength: shownStrength,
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

    // Inside the detector, whose focus then belongs to the same control.
    final spoken = Semantics(
      button: true,
      enabled: available,
      selected: selected,
      label: works ? "$text, in progress" : text,
      hint: hint,
      excludeSemantics: true,
      onTap: available && idle ? run : null,
      child: face,
    );
    final button = FocusableActionDetector(
      enabled: available,
      autofocus: autofocus,
      focusNode: focusNode,
      mouseCursor: available && idle
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onShowFocusHighlight: (on) => focused.value = on,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            pressCenter();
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
          onTapDown: available && idle
              ? (details) => pressAt(details.localPosition)
              : null,
          onTapUp: available && idle
              ? (_) {
                  release();
                  unawaited(run());
                }
              : null,
          onTapCancel: available ? release : null,
          excludeFromSemantics: true,
          child: _touches
              ? ConstrainedBox(
                  constraints: const BoxConstraints(
                    minWidth: _finger,
                    minHeight: _finger,
                  ),
                  child: Center(widthFactor: 1, heightFactor: 1, child: spoken),
                )
              : spoken,
        ),
      ),
    );

    return ButtonFailure(
      fault: fault.value,
      reached: hovered.value || focused.value,
      onDismiss: () => fault.value = null,
      child: Semantics(
        container: true,
        child: switch (tooltip ?? (iconOnly ? label : null)) {
          final message? => Tooltip(message: message, child: button),
          null => button,
        },
      ),
    );
  }
}

/// Presses a [Button] from somewhere else, such as Enter in the field before
/// it, and tells whether its action runs.
class ButtonController extends ChangeNotifier {
  VoidCallback? _press;
  bool _running = false;

  bool get running => _running;

  /// Presses the button. Does nothing while the button is unavailable or busy.
  void press() {
    if (!_running) _press?.call();
  }

  // Only the button tells this.
  // ignore: avoid_positional_boolean_parameters
  void _ran(bool running) {
    _running = running;
    notifyListeners();
  }
}

ButtonController useButtonController() {
  final controller = useMemoized(ButtonController.new);
  useEffect(() => controller.dispose, [controller]);
  return controller;
}

/// Whether another route, such as a dialog, lies over the page of [context].
/// Pages nest, so a dialog may lie over any page around it.
bool _isCovered(BuildContext context) {
  var route = ModalRoute.of(context);
  while (route != null) {
    if (!route.isCurrent) return true;
    final navigator = route.navigator;
    if (navigator == null) return false;
    route = ModalRoute.of(navigator.context);
  }
  return false;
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
