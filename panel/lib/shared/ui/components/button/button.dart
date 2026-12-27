import "package:typewriter_panel/typewriter_panel.dart";

export "button_face.dart";
export "button_failure.dart";
export "button_hold.dart";
export "button_label.dart";
export "button_palette.dart";
export "button_wave.dart";
export "hold_card.dart";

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
///
/// With a [hold] it acts once a person held it for that long, by pointer, by
/// touch, or by the keys that press it. A short press only says so.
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
    this.hold,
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
    this.hold,
    this.command,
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
       doneLabel = null;

  final String label;

  /// Takes its size and color from the button.
  final Widget? icon;

  /// Stands at the far end, such as the arrow of a button that opens a choice.
  /// The label is then a value: it stands at the start of a wider button, and
  /// changes at once instead of being typed.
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

  /// Asks a person to hold the button, for what cannot be undone.
  final ButtonHold? hold;

  /// The command that does the same, whose keys the button shows. A button
  /// with only an icon shows them in its tooltip. The main button of a dialog
  /// has [ItemCommands.mainAction] by itself, see [DialogMainAction].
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

  /// How long a hint stays after a press that was too short.
  static const _hintShows = Duration(seconds: 2);

  /// An action that ends sooner never shows that it was busy.
  static const _busyAfter = Duration(milliseconds: 120);

  /// A quick tap still sinks all the way.
  static const _shortestPress = Duration(milliseconds: 80);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final hover = useSpring(still: still);
    final press = useSpring(still: still);
    final failure = useSpring(still: still);
    final glow = useSpring(still: still);
    final ink = useAnimationController(
      duration: const Duration(milliseconds: 220),
    );
    final drain = useAnimationController(
      duration: const Duration(milliseconds: 160),
    );
    // What a hold filled, once it acted. Gone too soon it would flash.
    final spent = useAnimationController(
      duration: const Duration(milliseconds: 360),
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
    final lingers = useState(false);
    final gripped = useState(false);
    final taught = useState(false);
    final forget = useRef<Timer?>(null);
    useEffect(
      () => () {
        watch.value?.cancel();
        rise.value?.cancel();
        forget.value?.cancel();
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

    final hold = this.hold;
    final near = available && (hovered.value || focused.value);
    useEffect(() {
      if (hold == null || !near) {
        lingers.value = false;
        return null;
      }
      final linger = Timer(PointingPortal.delay, () => lingers.value = true);
      return linger.cancel;
    }, [near, hold == null]);

    void pressAt(Offset place) {
      rise.value?.cancel();
      pressedAt.value = place;
      down.value = true;
      drain.value = 0;
      // Held ink sweeps along with the time instead.
      ink.value = 0;
      if (!still && hold == null) ink.forward();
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

    // The callbacks only run once the clock exists.
    late final HoldClock clock;

    void teach() {
      taught.value = true;
      forget.value?.cancel();
      forget.value = Timer(_hintShows, () => taught.value = false);
    }

    void letGo() {
      if (down.value) release();
      if (!clock.gripped) return;
      clock.letGo();
      gripped.value = false;
      teach();
    }

    clock = useHoldClock(
      hold,
      onHeld: () {
        spent.reverse(from: 1);
        gripped.value = false;
        taught.value = false;
        lingers.value = false;
        if (usesTouch) {
          unawaited(switch (hold!.weight) {
            HoldWeight.light => HapticFeedback.lightImpact(),
            HoldWeight.heavy => HapticFeedback.mediumImpact(),
            HoldWeight.permanent => HapticFeedback.heavyImpact(),
          });
        }
        unawaited(run());
      },
      onLetGo: letGo,
    );
    useEffect(() {
      if (!available) letGo();
      return null;
    }, [available]);

    void holdAt(Offset place) {
      if (!idle) return;
      pressAt(place);
      clock.grip();
      gripped.value = true;
    }

    void pressCenter() {
      if (!idle || !context.mounted) return;
      final center = (context.size ?? Size.zero).center(Offset.zero);
      if (hold == null) {
        pressAt(center);
        release();
        unawaited(run());
        return;
      }
      if (clock.heldByKeys) return;
      if (!clock.gripKeys()) return teach();
      pressAt(center);
      gripped.value = true;
    }

    controller?._press = available ? pressCenter : null;
    final dialog = strength == ButtonStrength.solid && !iconOnly
        ? DialogMainAction.of(context)
        : null;
    final offer = useMemoized(Object.new);
    useEffect(
      () =>
          () => dialog?.withdraw(offer),
      [dialog],
    );
    dialog?.offer(offer, available ? pressCenter : null);
    final command =
        this.command ?? (dialog == null ? null : ItemCommands.mainAction);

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
                        typed: trailing == null,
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

    final surface = Surface.colorOf(context);
    final face = ListenableBuilder(
      listenable: Listenable.merge([
        hover.controller,
        press.controller,
        failure.controller,
        glow.controller,
        ink,
        drain,
        spent,
        jam,
        clock.progress,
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
          weight: hold?.weight ?? HoldWeight.light,
          held: clock.progress.value,
          gripped: gripped.value,
          spent: still ? 0 : Curves.easeInOut.transform(spent.value),
          surface: surface,
          still: still,
          direction: Directionality.of(context),
        );
        final shake = sin(jam.value * pi * 6) * 6 * (1 - jam.value);
        return Transform.translate(
          offset: Offset(shake + paint.tremble, 0),
          child: CustomPaint(
            painter: paint.base,
            child: Transform.translate(
              offset: Offset(0, still ? 0 : paint.travel),
              child: Transform.scale(
                scale: still ? 1 : paint.scale,
                child: CustomPaint(
                  painter: paint.face,
                  child: InkedContent(paint: paint, child: content(paint)),
                ),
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
      hint: hold == null
          ? hint
          : [?hint, ButtonHold.ask(label), hold.outcome].join(". "),
      excludeSemantics: true,
      onTap: available && idle ? run : null,
      child: face,
    );
    // One without a face looks like its icon and words.
    final shaped = strength == ButtonStrength.plain
        ? spoken
        : Bone(radius: size.radius, child: spoken);
    final target = usesTouch
        ? ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: _finger,
              minHeight: _finger,
            ),
            child: Center(widthFactor: 1, heightFactor: 1, child: shaped),
          )
        : shaped;
    final button = FocusableActionDetector(
      enabled: available,
      autofocus: autofocus,
      focusNode: focusNode,
      mouseCursor: available && idle
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onShowFocusHighlight: (on) => focused.value = on,
      onFocusChange: (has) {
        if (!has && clock.heldByKeys) letGo();
      },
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
        child: hold == null
            ? GestureDetector(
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
                child: target,
              )
            : HoldDetector(
                onHold: available ? holdAt : null,
                onLetGo: letGo,
                child: target,
              ),
      ),
    );

    final Widget told;
    if (hold != null && available) {
      told = HoldHint(
        hold: hold,
        label: label,
        color: color ?? context.colors.brand,
        progress: clock.progress,
        spent: spent,
        shown:
            idle &&
            fault.value == null &&
            !done.value &&
            // A mouse takes the words along when it leaves. A finger is gone as
            // soon as it learned something.
            (gripped.value ||
                lingers.value ||
                taught.value && (near || usesTouch)),
        child: button,
      );
    } else {
      told = switch (tooltip ?? (iconOnly ? label : null)) {
        final message? => Tooltip(
          message: message,
          command: iconOnly ? command : null,
          child: button,
        ),
        null => button,
      };
    }
    return ButtonFailure(
      fault: fault.value,
      reached: hovered.value || focused.value,
      onDismiss: () => fault.value = null,
      child: Semantics(container: true, child: told),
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

/// The controller of the button in each row, for rows built by a list.
ButtonController Function(Object row) useButtonControllers() {
  final controllers = useMemoized(() => <Object, ButtonController>{});
  useEffect(
    () => () {
      for (final controller in controllers.values) {
        controller.dispose();
      }
    },
    const [],
  );
  return (row) => controllers.putIfAbsent(row, ButtonController.new);
}

/// Presses a button inside something that unfolds, which has to be open first.
extension PressInside on ButtonController {
  void pressIn(ExpansibleController fold) {
    if (fold.isExpanded) return press();
    fold.expand();
    WidgetsBinding.instance.addPostFrameCallback((_) => press());
  }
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
