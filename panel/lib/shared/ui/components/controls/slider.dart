import "package:typewriter_panel/typewriter_panel.dart";

/// Sets a number by feel, between a [minimum] and a [maximum].
///
/// The knob lies flat in its groove and pops out a little once a person reaches
/// it. The direction keys along the slider change the value, with Shift in
/// bigger steps, and the other two go on to the next control. A person can also
/// type the number: the knob follows every digit.
class Slider extends HookWidget {
  const Slider({
    required this.value,
    required this.onChanged,
    this.onChangeEnd,
    this.minimum = 0,
    this.maximum = 1,
    this.divisions,
    this.axis = Axis.horizontal,
    this.display,
    this.typedUnit = 1,
    this.showTicks = true,
    this.showBubble = true,
    this.jumps = true,
    this.semanticLabel,
    this.focusNode,
    this.statesController,
    this.color,
    this.knobColor,
    this.grooveColor,
    this.gradient,
    this.checkered = false,
    this.thickness = 6,
    super.key,
  }) : assert(minimum < maximum),
       assert(divisions == null || divisions > 0);

  final double value;
  final double minimum;
  final double maximum;

  /// Into how many steps the range is divided, or null when every value goes.
  final int? divisions;

  /// Receives every value on the way, or null while it cannot be changed.
  final ValueChanged<double>? onChanged;

  /// Receives the last value once a person lets go.
  final ValueChanged<double>? onChangeEnd;
  final Axis axis;

  /// Writes a value the way a person should read it.
  final String Function(double value)? display;

  /// What a typed one stands for, such as 0.01 where [display] writes percents.
  final double typedUnit;
  final bool showTicks;

  /// Whether the value stands above the knob while it moves.
  final bool showBubble;

  /// Whether a click beside the knob moves it there.
  final bool jumps;
  final String? semanticLabel;
  final FocusNode? focusNode;
  final WidgetStatesController? statesController;
  final Color? color;
  final Color? knobColor;
  final Color? grooveColor;

  /// Fills the whole groove with what each value looks like.
  final Gradient? gradient;

  /// Whether a pattern shows through a [gradient] that is see through.
  final bool checkered;
  final double thickness;

  static const _knob = 20.0;

  static double get _room => usesTouch ? 44 : 32;

  double get _step => divisions == null ? (maximum - minimum) / 100 : _division;
  double get _division => (maximum - minimum) / divisions!;

  double _settle(double value) {
    final bounded = clampDouble(value, minimum, maximum);
    if (divisions == null) return bounded;
    return clampDouble(
      minimum + ((bounded - minimum) / _division).round() * _division,
      minimum,
      maximum,
    );
  }

  double _share(double value) =>
      clampDouble((value - minimum) / (maximum - minimum), 0, 1);

  String _text(double value) =>
      display?.call(value) ??
      (value == value.roundToDouble()
          ? value.round().toString()
          : value.toStringAsFixed(2));

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final hovered = useState(false);
    final focused = useState(false);
    final held = useState(false);
    final nudged = useState(false);
    final grip = useRef<double>(0);
    final last = useRef(value);
    final nudgeEnd = useRef<Timer?>(null);
    useEffect(
      () =>
          () => nudgeEnd.value?.cancel(),
      const [],
    );
    // What a person is typing, and the value from before they began.
    final typed = useState("");
    final before = useRef(value);
    final typedEnd = useRef<Timer?>(null);
    useEffect(
      () =>
          () => typedEnd.value?.cancel(),
      const [],
    );
    final available = onChanged != null;
    final ownNode = useFocusNode(debugLabel: "Slider");
    final node = focusNode ?? ownNode;
    final reach = useSpringTo(
      available && (hovered.value || focused.value || held.value) ? 1 : 0,
      still: still,
    );
    final press = useSpringTo(held.value ? 1 : 0, still: still);
    // A held knob is under the finger. Every other change glides there.
    final place = useSpringTo(
      _share(value),
      still: still || held.value && divisions == null,
      stiffness: 1400,
      damping: 70,
    );
    final bubble = useSpringTo(
      typed.value.isNotEmpty || showBubble && (held.value || nudged.value)
          ? 1
          : 0,
      still: still,
      stiffness: 1200,
      damping: 60,
    );
    useEffect(() {
      statesController
        ?..update(WidgetState.hovered, hovered.value)
        ..update(WidgetState.focused, focused.value)
        ..update(WidgetState.pressed, held.value)
        ..update(WidgetState.disabled, !available);
      return null;
    }, [statesController, hovered.value, focused.value, held.value, available]);

    void set(double next) {
      final settled = _settle(next);
      last.value = settled;
      if (settled != value) onChanged?.call(settled);
    }

    void finishTyping() {
      typedEnd.value?.cancel();
      if (typed.value.isEmpty) return;
      typed.value = "";
      onChangeEnd?.call(last.value);
    }

    void type(String next) {
      if (typed.value.isEmpty) before.value = value;
      typed.value = next;
      typedEnd.value?.cancel();
      typedEnd.value = Timer(_typingPause, () {
        if (context.mounted) finishTyping();
      });
      final number = double.tryParse(next.replaceAll(",", "."));
      set(number == null ? before.value : number * typedUnit);
    }

    /// Reads [event] as part of a number. False when it is something else.
    bool readTyped(KeyEvent event) {
      final now = typed.value;
      if (now.isNotEmpty) {
        if (NavigationCommands.dismiss.read(event) != null) {
          set(before.value);
          finishTyping();
          return true;
        }
        if (ItemCommands.activate.read(event) != null) {
          finishTyping();
          return true;
        }
        if (FieldCommands.eraseBefore.read(event) != null) {
          type(now.substring(0, now.length - 1));
          return true;
        }
      }
      if (HeldKey.primary.isHeld) return false;
      final character = event.character ?? "";
      final next = "$now$character";
      final fits =
          character.isNotEmpty &&
          RegExp(minimum < 0 ? _signedNumber : _number).hasMatch(next);
      if (fits) type(next);
      return fits;
    }

    void nudge(double by) {
      finishTyping();
      set(value + by);
      onChangeEnd?.call(last.value);
      nudged.value = true;
      nudgeEnd.value?.cancel();
      nudgeEnd.value = Timer(const Duration(milliseconds: 900), () {
        if (context.mounted) nudged.value = false;
      });
    }

    double along(Offset position) {
      final size = context.size!;
      final length =
          (axis == Axis.horizontal ? size.width : size.height) - _knob;
      final distance = axis == Axis.horizontal
          ? position.dx
          : size.height - position.dy;
      final leftToRight =
          axis == Axis.vertical ||
          Directionality.of(context) == TextDirection.ltr;
      final share = (distance - _knob / 2) / length;
      return leftToRight ? share : 1 - share;
    }

    void start(Offset position) {
      // The arrow keys go on from where the pointer put the knob.
      node.requestFocus();
      finishTyping();
      last.value = value;
      final share = along(position);
      final length =
          (axis == Axis.horizontal
              ? context.size!.width
              : context.size!.height) -
          _knob;
      // Taking the knob by its edge must not move it.
      final onKnob = (share - _share(value)).abs() * length <= _knob / 2 + 4;
      grip.value = onKnob ? _share(value) - share : 0;
      if (!onKnob && !jumps) grip.value = double.nan;
      held.value = !grip.value.isNaN;
      if (held.value && !onKnob) set(minimum + share * (maximum - minimum));
    }

    void move(Offset position) {
      if (!held.value) return;
      set(minimum + (along(position) + grip.value) * (maximum - minimum));
    }

    void end() {
      if (!held.value) return;
      held.value = false;
      onChangeEnd?.call(last.value);
    }

    KeyEventResult key(FocusNode node, KeyEvent event) {
      if (!available || event is KeyUpEvent) return KeyEventResult.ignored;
      if (readTyped(event)) return KeyEventResult.handled;
      final direction = FieldCommands.changeValue
          .readIn(context, event)
          ?.argument;
      final leftToRight = Directionality.of(context) == TextDirection.ltr;
      final by = switch ((axis, direction)) {
        (Axis.horizontal, TraversalDirection.right) => leftToRight ? 1 : -1,
        (Axis.horizontal, TraversalDirection.left) => leftToRight ? -1 : 1,
        (Axis.vertical, TraversalDirection.up) => 1,
        (Axis.vertical, TraversalDirection.down) => -1,
        _ => 0,
      };
      if (by != 0) {
        final bigger = HeldCommands.biggerSteps.isHeld;
        nudge(by * _step * (bigger ? _bigger : 1));
      } else if (FieldCommands.bigStepUp.read(event) != null) {
        nudge(_step * _bigger);
      } else if (FieldCommands.bigStepDown.read(event) != null) {
        nudge(-_step * _bigger);
      } else if (FieldCommands.first.read(event) != null) {
        nudge(minimum - value);
      } else if (FieldCommands.last.read(event) != null) {
        nudge(maximum - value);
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }

    final colors = context.colors;
    final well = WellColors.of(context, fill: grooveColor);
    final horizontal = axis == Axis.horizontal;
    final drawing = ListenableBuilder(
      listenable: Listenable.merge([
        reach.controller,
        press.controller,
        place.controller,
        bubble.controller,
      ]),
      builder: (context, _) => CustomPaint(
        size: horizontal
            ? Size(double.infinity, _room)
            : Size(_room, double.infinity),
        painter: _SliderPainter(
          share: place.value,
          touch: ControlTouch(
            reach: reach.value,
            press: press.value,
            ring: focused.value,
          ),
          axis: axis,
          reversed:
              horizontal && Directionality.of(context) == TextDirection.rtl,
          thickness: thickness,
          divisions: showTicks ? divisions : null,
          well: well,
          gradient: gradient,
          checkered: checkered,
          color: color ?? colors.brand,
          knob: knobColor ?? Colors.white,
          ring: colors.focusRing,
          bubble: bubble.value,
          bubbleFill: colors.surfaceEmphasized,
          text: typed.value.isEmpty ? _text(value) : typed.value,
          textStyle: Theme.of(context).textTheme.labelMedium!
              .copyWith(color: colors.contentPrimary),
        ),
      ),
    );

    return Semantics(
      container: true,
      slider: true,
      label: semanticLabel,
      enabled: available,
      value: _text(value),
      increasedValue: _text(_settle(value + _step)),
      decreasedValue: _text(_settle(value - _step)),
      onIncrease: available ? () => nudge(_step) : null,
      onDecrease: available ? () => nudge(-_step) : null,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: key,
        child: FocusableActionDetector(
          enabled: available,
          focusNode: node,
          onShowHoverHighlight: (on) => hovered.value = on,
          onShowFocusHighlight: (on) => focused.value = on,
          onFocusChange: (has) {
            if (!has) finishTyping();
          },
          mouseCursor: available
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            dragStartBehavior: DragStartBehavior.down,
            onTapDown: available
                ? (details) => start(details.localPosition)
                : null,
            onTapUp: available ? (_) => end() : null,
            onHorizontalDragStart: available && horizontal
                ? (details) => start(details.localPosition)
                : null,
            onHorizontalDragUpdate: available && horizontal
                ? (details) => move(details.localPosition)
                : null,
            onHorizontalDragEnd: available && horizontal ? (_) => end() : null,
            onHorizontalDragCancel: end,
            onVerticalDragStart: available && !horizontal
                ? (details) => start(details.localPosition)
                : null,
            onVerticalDragUpdate: available && !horizontal
                ? (details) => move(details.localPosition)
                : null,
            onVerticalDragEnd: available && !horizontal ? (_) => end() : null,
            onVerticalDragCancel: end,
            child: Opacity(opacity: available ? 1 : 0.38, child: drawing),
          ),
        ),
      ),
    );
  }

  static const _bigger = 10;

  /// A digit after this starts a new number.
  static const _typingPause = Duration(milliseconds: 1400);
  static const _number = r"^\d*[.,]?\d*$";
  static const _signedNumber = r"^-?\d*[.,]?\d*$";
}

final class _SliderPainter extends CustomPainter {
  const _SliderPainter({
    required this.share,
    required this.touch,
    required this.axis,
    required this.reversed,
    required this.thickness,
    required this.divisions,
    required this.well,
    required this.gradient,
    required this.checkered,
    required this.color,
    required this.knob,
    required this.ring,
    required this.bubble,
    required this.bubbleFill,
    required this.text,
    required this.textStyle,
  });

  final double share;
  final ControlTouch touch;
  final Axis axis;
  final bool reversed;
  final double thickness;
  final int? divisions;
  final WellColors well;
  final Gradient? gradient;
  final bool checkered;
  final Color color;
  final Color knob;
  final Color ring;
  final double bubble;
  final Color bubbleFill;
  final String text;
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final horizontal = axis == Axis.horizontal;
    final length = (horizontal ? size.width : size.height) - Slider._knob;
    Offset at(double share) {
      final along = Slider._knob / 2 + length * share;
      if (!horizontal) return Offset(size.width / 2, size.height - along);
      return Offset(reversed ? size.width - along : along, size.height / 2);
    }

    RRect bar(Offset from, Offset to) => RRect.fromRectAndRadius(
      Rect.fromPoints(from, to).inflate(thickness / 2),
      Radius.circular(thickness / 2),
    );

    paintWell(
      canvas,
      bar(at(0), at(1)),
      colors: well,
      sunk: touch.reach,
      depth: 2,
    );
    final center = at(share);
    if (gradient case final gradient?) {
      _paintColors(canvas, bar(at(0), at(1)), gradient);
    } else if (share > 0) {
      canvas.drawRRect(bar(at(0), center), Paint()..color = color);
    }
    final divisions = this.divisions;
    // Closer together, ticks turn into a line of their own.
    if (divisions != null && length / divisions >= 10) {
      for (var tick = 0; tick <= divisions; tick++) {
        final place = tick / divisions;
        canvas.drawCircle(
          at(place),
          1.25,
          Paint()
            ..color = place <= share
                ? Colors.white.withValues(alpha: 0.6)
                : textStyle.color!.withValues(alpha: 0.35),
        );
      }
    }

    final squeeze = 1 - 0.06 * clampDouble(touch.press, 0, 1);
    final shape = RRect.fromRectAndRadius(
      Rect.fromCircle(center: center, radius: Slider._knob / 2 * squeeze),
      const Radius.circular(Slider._knob),
    );
    canvas.drawShadow(Path()..addRRect(shape), Colors.black, 1.5, false);
    final lift = paintPiece(canvas, shape, color: knob, popped: touch.popped);
    if (touch.ring) {
      paintRing(canvas, shape.shift(Offset(0, lift)), ring, gap: 3);
    }
    if (bubble > 0.01) _paintBubble(canvas, size, center);
  }

  void _paintColors(Canvas canvas, RRect groove, Gradient gradient) {
    final area = groove.outerRect;
    canvas
      ..save()
      ..clipRRect(groove);
    if (checkered) {
      paintCheckers(canvas, area);
    }
    canvas
      ..drawRect(area, Paint()..shader = gradient.createShader(area))
      ..restore();
  }

  void _paintBubble(Canvas canvas, Size size, Offset center) {
    final words = TextPainter(
      text: TextSpan(text: text, style: textStyle),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final height = words.height + 8;
    final width = max(words.width + 16, height);
    final rise = Slider._knob / 2 + 8 + height / 2;
    final middle = Offset(
      size.width <= width
          ? size.width / 2
          : clampDouble(center.dx, width / 2, size.width - width / 2),
      center.dy - rise,
    );
    canvas
      ..save()
      ..translate(middle.dx, middle.dy + height / 2)
      ..scale(bubble)
      ..translate(0, -height / 2)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: width, height: height),
          const Radius.circular(8),
        ),
        Paint()..color = bubbleFill,
      );
    words.paint(canvas, Offset(-words.width / 2, -words.height / 2));
    canvas.restore();
    words.dispose();
  }

  @override
  bool shouldRepaint(_SliderPainter old) => true;
}
