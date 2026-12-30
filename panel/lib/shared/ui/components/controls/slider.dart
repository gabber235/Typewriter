import "package:typewriter_panel/typewriter_panel.dart";

/// The numbers a [Slider] goes through.
@immutable
final class SliderRange {
  const SliderRange(
    this.minimum,
    this.maximum, {
    double? lowest,
    double? highest,
    this.divisions,
  }) : lowest = lowest ?? minimum,
       highest = highest ?? maximum,
       assert(minimum < maximum),
       assert(lowest == null || lowest <= minimum),
       assert(highest == null || highest >= maximum),
       assert(divisions == null || divisions > 0);

  /// The ends of the groove.
  final double minimum;
  final double maximum;

  /// How far a typed number may go past each end, for ends that are only the
  /// usual values. They may be infinite.
  final double lowest;
  final double highest;

  /// Into how many steps the range is divided, or null when every value goes.
  final int? divisions;

  double get length => maximum - minimum;
  double get step => length / (divisions ?? 100);

  /// The nearest value a person can choose.
  double settle(double value) {
    final bounded = clampDouble(value, lowest, highest);
    if (divisions == null) return bounded;
    return clampDouble(
      minimum + ((bounded - minimum) / step).round() * step,
      lowest,
      highest,
    );
  }

  /// How far along the groove [value] stands.
  double share(double value) => clampDouble((value - minimum) / length, 0, 1);

  /// The value at this [share] of the groove.
  double at(double share) => minimum + clampDouble(share, 0, 1) * length;
}

/// How a [Slider] looks, where that differs from every other.
@immutable
final class SliderLook {
  const SliderLook({
    this.color,
    this.knob,
    this.groove,
    this.thickness = 6,
    this.gradient,
    this.checkered = false,
    this.showTicks = true,
    this.showBubble = true,
  });

  final Color? color;
  final Color? knob;
  final Color? groove;
  final double thickness;

  /// Fills the whole groove with what each value looks like.
  final Gradient? gradient;

  /// Whether a pattern shows through a [gradient] that is see through.
  final bool checkered;
  final bool showTicks;

  /// Whether the value stands above the knob while it moves.
  final bool showBubble;
}

/// Sets a number in a [range] by feel.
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
    this.range = const SliderRange(0, 1),
    this.axis = Axis.horizontal,
    this.display,
    this.typedUnit = 1,
    this.jumps = true,
    this.look = const SliderLook(),
    this.semanticLabel,
    this.statesController,
    super.key,
  });

  final double value;
  final SliderRange range;

  /// Receives every value on the way, or null while it cannot be changed.
  final ValueChanged<double>? onChanged;

  /// Receives the last value once a person lets go.
  final ValueChanged<double>? onChangeEnd;
  final Axis axis;

  /// Writes a value the way a person should read it.
  final String Function(double value)? display;

  /// What a typed one stands for, such as 0.01 where [display] writes percents.
  final double typedUnit;

  /// Whether a click beside the knob moves it there.
  final bool jumps;
  final SliderLook look;
  final String? semanticLabel;
  final WidgetStatesController? statesController;

  static const _knob = 20.0;

  static double get _room => usesTouch ? 44 : 32;

  /// The value a person means with the number they typed so far.
  double? _read(String typed) {
    final number = double.tryParse(typed.replaceAll(",", "."));
    return number == null ? null : number * typedUnit;
  }

  /// Why the value is not what a person typed, or null when it is.
  String? _correction(String typed) {
    final meant = _read(typed) ?? (typed == "-" ? -double.minPositive : null);
    if (meant == null) return null;
    if (meant < range.lowest) return "at least ${_text(range.lowest)}";
    if (meant > range.highest) return "at most ${_text(range.highest)}";
    final settled = range.settle(meant);
    final off = (settled - meant).abs();
    return typed != "-" && off > (range.length) * 1e-6
        ? "becomes ${_text(settled)}"
        : null;
  }

  /// What the bubble says while a person types: the number with its unit, and
  /// what happens with it.
  TextSpan _typing(String typed, TextStyle style, TypewriterColors colors) {
    final unit = RegExp(r"^([^\d−-]*)[−-]?[\d.,\s]*\d(.*)$")
        .firstMatch(_text(value));
    final quiet = style.copyWith(color: colors.contentSecondary);
    return TextSpan(
      style: style,
      children: [
        TextSpan(text: unit?.group(1), style: quiet),
        TextSpan(text: typed.replaceFirst("-", "−")),
        TextSpan(
          text: "|",
          style: style.copyWith(color: colors.focusRing),
        ),
        TextSpan(text: unit?.group(2), style: quiet),
        if (_correction(typed) case final correction?)
          TextSpan(text: "  $correction", style: quiet),
      ],
    );
  }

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
    final typed = useState<String?>(null);
    final before = useRef(value);
    final typedEnd = useRef<Timer?>(null);
    useEffect(
      () =>
          () => typedEnd.value?.cancel(),
      const [],
    );
    final available = onChanged != null;
    final node = useFocusNode(debugLabel: "Slider");
    final reach = useSpringTo(
      available && (hovered.value || focused.value || held.value) ? 1 : 0,
      still: still,
    );
    final press = useSpringTo(held.value ? 1 : 0, still: still);
    // A held knob is under the finger. Every other change glides there.
    final place = useSpringTo(
      range.share(value),
      still: still || held.value && range.divisions == null,
      stiffness: 1400,
      damping: 70,
    );
    final bubble = useSpringTo(
      typed.value != null ||
              look.showBubble &&
                  (held.value ||
                      nudged.value ||
                      // The knob alone cannot show a value past the end.
                      value < range.minimum ||
                      value > range.maximum)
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
      final settled = range.settle(next);
      last.value = settled;
      if (settled != value) onChanged?.call(settled);
    }

    void finishTyping() {
      typedEnd.value?.cancel();
      if (typed.value == null) return;
      typed.value = null;
      onChangeEnd?.call(last.value);
    }

    void type(String next) {
      if (typed.value == null) before.value = value;
      typed.value = next;
      typedEnd.value?.cancel();
      typedEnd.value = Timer(_typingPause, () {
        if (context.mounted) finishTyping();
      });
      set(_read(next) ?? before.value);
    }

    /// Reads [event] as part of a number. False when it is something else.
    bool readTyped(KeyEvent event) {
      final now = typed.value;
      if (now != null) {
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
          type(now.isEmpty ? now : now.substring(0, now.length - 1));
          return true;
        }
      }
      if (HeldKey.primary.isHeld) return false;
      final character = event.character ?? "";
      final number = now ?? "";
      // A minus turns the number around, wherever a person is in it.
      final turns = character == "-" || character == "−";
      final next = !turns
          ? "$number$character"
          : number.startsWith("-")
          ? number.substring(1)
          : "-$number";
      final fits = character.isNotEmpty && RegExp(_number).hasMatch(next);
      if (fits) type(next);
      return fits;
    }

    void nudge(double by) {
      finishTyping();
      // The keys stop at the end of the groove too, unless a typed number went
      // past it already.
      set(
        clampDouble(
          value + by,
          value < range.minimum ? range.lowest : range.minimum,
          value > range.maximum ? range.highest : range.maximum,
        ),
      );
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
      final onKnob =
          (share - range.share(value)).abs() * length <= _knob / 2 + 4;
      grip.value = onKnob ? range.share(value) - share : 0;
      if (!onKnob && !jumps) grip.value = double.nan;
      held.value = !grip.value.isNaN;
      if (held.value && !onKnob) set(range.at(share));
    }

    void move(Offset position) {
      if (!held.value) return;
      set(range.at(along(position) + grip.value));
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
        nudge(by * range.step * (bigger ? _bigger : 1));
      } else if (FieldCommands.bigStepUp.read(event) != null) {
        nudge(range.step * _bigger);
      } else if (FieldCommands.bigStepDown.read(event) != null) {
        nudge(-range.step * _bigger);
      } else if (FieldCommands.first.read(event) != null) {
        nudge(range.minimum - value);
      } else if (FieldCommands.last.read(event) != null) {
        nudge(range.maximum - value);
      } else {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }

    final colors = context.colors;
    final well = WellColors.of(context, fill: look.groove);
    final horizontal = axis == Axis.horizontal;
    final bubbleStyle = Theme.of(context).textTheme.labelMedium!
        .copyWith(color: colors.contentPrimary);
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
          look: look,
          divisions: look.showTicks ? range.divisions : null,
          well: well,
          color: look.color ?? colors.brand,
          ring: colors.focusRing,
          bubble: _Bubble(
            grown: bubble.value,
            fill: colors.surfaceEmphasized,
            words: switch (typed.value) {
              final typed? => _typing(typed, bubbleStyle, colors),
              null => TextSpan(text: _text(value), style: bubbleStyle),
            },
          ),
          tick: colors.contentPrimary.withValues(alpha: 0.35),
        ),
      ),
    );

    return Semantics(
      container: true,
      slider: true,
      label: semanticLabel,
      enabled: available,
      value: _text(value),
      increasedValue: _text(range.settle(value + range.step)),
      decreasedValue: _text(range.settle(value - range.step)),
      onIncrease: available ? () => nudge(range.step) : null,
      onDecrease: available ? () => nudge(-range.step) : null,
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
            onHorizontalDragCancel: available && horizontal ? end : null,
            onVerticalDragStart: available && !horizontal
                ? (details) => start(details.localPosition)
                : null,
            onVerticalDragUpdate: available && !horizontal
                ? (details) => move(details.localPosition)
                : null,
            onVerticalDragEnd: available && !horizontal ? (_) => end() : null,
            onVerticalDragCancel: available && !horizontal ? end : null,
            child: Opacity(opacity: available ? 1 : 0.38, child: drawing),
          ),
        ),
      ),
    );
  }

  static const _bigger = 10;

  /// A digit after this starts a new number.
  static const _typingPause = Duration(milliseconds: 1400);
  static const _number = r"^-?\d*[.,]?\d*$";
}

/// The value above the knob, and how far it has grown out of it.
final class _Bubble {
  const _Bubble({required this.grown, required this.fill, required this.words});

  final double grown;
  final Color fill;
  final TextSpan words;
}

final class _SliderPainter extends CustomPainter {
  const _SliderPainter({
    required this.share,
    required this.touch,
    required this.axis,
    required this.reversed,
    required this.look,
    required this.divisions,
    required this.well,
    required this.color,
    required this.ring,
    required this.bubble,
    required this.tick,
  });

  final double share;
  final ControlTouch touch;
  final Axis axis;
  final bool reversed;
  final SliderLook look;
  final int? divisions;
  final WellColors well;
  final Color color;
  final Color ring;
  final _Bubble bubble;
  final Color tick;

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
      Rect.fromPoints(from, to).inflate(look.thickness / 2),
      Radius.circular(look.thickness / 2),
    );

    paintWell(
      canvas,
      bar(at(0), at(1)),
      colors: well,
      sunk: touch.reach,
      depth: 2,
    );
    final center = at(share);
    if (look.gradient case final gradient?) {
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
                : this.tick,
        );
      }
    }

    final squeeze = 1 - 0.06 * clampDouble(touch.press, 0, 1);
    final shape = RRect.fromRectAndRadius(
      Rect.fromCircle(center: center, radius: Slider._knob / 2 * squeeze),
      const Radius.circular(Slider._knob),
    );
    canvas.drawShadow(Path()..addRRect(shape), Colors.black, 1.5, false);
    final lift = paintPiece(
      canvas,
      shape,
      color: look.knob ?? Colors.white,
      popped: touch.popped,
    );
    if (touch.ring) {
      paintRing(canvas, shape.shift(Offset(0, lift)), ring, gap: 3);
    }
    if (bubble.grown > 0.01) _paintBubble(canvas, size, center);
  }

  void _paintColors(Canvas canvas, RRect groove, Gradient gradient) {
    final area = groove.outerRect;
    canvas
      ..save()
      ..clipRRect(groove);
    if (look.checkered) {
      paintCheckers(canvas, area);
    }
    canvas
      ..drawRect(area, Paint()..shader = gradient.createShader(area))
      ..restore();
  }

  void _paintBubble(Canvas canvas, Size size, Offset center) {
    final words = TextPainter(
      text: bubble.words,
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
      ..scale(bubble.grown)
      ..translate(0, -height / 2)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset.zero, width: width, height: height),
          const Radius.circular(8),
        ),
        Paint()..color = bubble.fill,
      );
    words.paint(canvas, Offset(-words.width / 2, -words.height / 2));
    canvas.restore();
    words.dispose();
  }

  @override
  bool shouldRepaint(_SliderPainter old) => true;
}
