part of "../portable_presentation_renderer.dart";

/// How a number moves: by [step], and never past [minimum] or [maximum].
@immutable
class _NumberSteps {
  const _NumberSteps({
    required this.step,
    required this.expected,
    this.minimum,
    this.maximum,
  });

  /// The most steps one movement takes.
  static const _most = 1000;

  final skir.DataValue? step;
  final skir.TypeUse? expected;
  final skir.DataValue? minimum;
  final skir.DataValue? maximum;

  /// [value] moved [by] steps, as far as it may go. Null where it cannot move.
  skir.DataValue? move(skir.DataValue value, int by) {
    if (by == 0) return value;
    final step =
        this.step ??
        switch (value) {
          skir.DataValue_floatWrapper() => skir.DataValue.wrapFloat(1),
          skir.DataValue_decimalWrapper() => skir.DataValue.wrapDecimal("1"),
          _ => skir.DataValue.wrapInteger("1"),
        };
    if (!_isPositive(step)) return null;
    var moved = value;
    for (var done = 0; done < by.abs() && done < _most; done++) {
      final next = stepPortableNumericValue(
        current: moved,
        step: step,
        expected: expected,
        direction: by.sign,
      );
      if (next == null || problemWith(next) != null) break;
      moved = next;
    }
    return moved == value ? null : moved;
  }

  static bool _isPositive(skir.DataValue value) =>
      (comparePortableNumericValues(value, skir.DataValue.wrapInteger("0")) ??
          0) >
      0;

  /// Says which numbers fit when [value] does not.
  String? problemWith(skir.DataValue value) {
    final low =
        minimum != null &&
        (comparePortableNumericValues(value, minimum!) ?? 0) < 0;
    final high =
        maximum != null &&
        (comparePortableNumericValues(value, maximum!) ?? 0) > 0;
    if (!low && !high) return null;
    String told(skir.DataValue limit) => portableExpressionDisplayText(limit);
    return switch ((minimum, maximum)) {
      (final minimum?, final maximum?) =>
        "Choose a number from ${told(minimum)} to ${told(maximum)}",
      (final minimum?, null) => "Choose ${told(minimum)} or more",
      (_, final maximum) => "Choose ${told(maximum!)} or less",
    };
  }
}

/// A number a person types, or moves with the arrows.
class _NumberFormat extends FieldFormat<skir.DataValue> {
  const _NumberFormat({
    required this.limits,
    required this.reads,
    required this.writes,
  });

  final _NumberSteps limits;
  final skir.DataValue Function(String text) reads;
  final String Function(skir.DataValue value) writes;

  @override
  String get name => "number";

  @override
  TextEntry get entry => const TextEntry(
    keyboard: TextInputType.numberWithOptions(signed: true, decimal: true),
  );

  @override
  bool get steps => true;

  @override
  String write(skir.DataValue value) => writes(value);

  @override
  skir.DataValue read(String text) => reads(text);

  @override
  String? check(skir.DataValue value) => limits.problemWith(value);

  @override
  TextEditingValue? step(TextEditingValue text, int by) {
    try {
      final value = read(text.text);
      if (value == skir.DataValue.unfilled) return null;
      final moved = limits.move(value, by);
      if (moved == null) return null;
      final written = write(moved);
      return TextEditingValue(
        text: written,
        selection: TextSelection.collapsed(offset: written.length),
      );
    } on FormatException {
      return null;
    }
  }
}

/// Changes a number while a person drags [child] sideways, as many steps from
/// where it was as the pointer is away. Coming back brings the number back.
class _NumberScrub extends HookWidget {
  const _NumberScrub({
    required this.enabled,
    required this.value,
    required this.onMoved,
    required this.child,
  });

  /// The way for one step, short enough to be quick and long enough to stop at
  /// the number one wants.
  static const _stride = 6.0;

  final bool enabled;

  /// The number as it is now. Every step changes it and builds this again, so
  /// a drag keeps the one it started with.
  final skir.DataValue value;

  /// Called with the number the drag started with and the steps away from it.
  final void Function(skir.DataValue from, int steps) onMoved;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final away = useRef(0.0);
    final told = useRef(0);
    final from = useRef(value);
    if (!enabled) return child;
    return Tooltip(
      message: "Drag sideways to change",
      excludeFromSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeLeftRight,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: (_) {
            away.value = 0;
            told.value = 0;
            from.value = value;
          },
          onHorizontalDragUpdate: (details) {
            away.value += details.delta.dx;
            final steps = (away.value / _stride).truncate();
            if (steps == told.value) return;
            told.value = steps;
            onMoved(from.value, steps);
          },
          child: child,
        ),
      ),
    );
  }
}
