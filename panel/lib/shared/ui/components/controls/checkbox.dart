import "package:typewriter_panel/typewriter_panel.dart";

/// Picks one thing out of several, or says yes or no to something.
///
/// Empty it is a small well. The tick fills it with a tile that pops out a
/// little once a person reaches it.
class Checkbox extends HookWidget {
  const Checkbox({
    required this.value,
    required this.onChanged,
    this.mixed = false,
    this.label,
    this.labelLeads = false,
    this.semanticLabel,
    this.focusNode,
    this.autofocus = false,
    this.statesController,
    this.color,
    this.tickColor,
    this.padding,
    super.key,
  });

  final bool value;

  /// Whether it stands for several things of which only some are ticked. The
  /// next click ticks all of them.
  final bool mixed;

  /// Receives the new value, or null while it cannot be changed.
  final ValueChanged<bool>? onChanged;

  /// Says what it ticks. The whole row then belongs to the checkbox.
  final Widget? label;
  final bool labelLeads;

  /// What a screen reader says for a checkbox whose label stands elsewhere.
  final String? semanticLabel;
  final FocusNode? focusNode;
  final bool autofocus;
  final WidgetStatesController? statesController;
  final Color? color;
  final Color? tickColor;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final next = mixed || !value;
    final onChanged = this.onChanged;
    return MergeSemantics(
      child: Semantics(
        label: semanticLabel,
        checked: value && !mixed,
        mixed: mixed,
        enabled: onChanged != null,
        onTap: onChanged == null ? null : () => onChanged(next),
        child: ControlDetector(
          onPressed: onChanged == null ? null : () => onChanged(next),
          label: label,
          labelLeads: labelLeads,
          focusNode: focusNode,
          autofocus: autofocus,
          statesController: statesController,
          padding: padding,
          builder: (context, touch) => CheckMark(
            value: value,
            mixed: mixed,
            touch: touch,
            color: color,
            tickColor: tickColor,
          ),
        ),
      ),
    );
  }
}

/// How a [Checkbox] looks, for a row that handles its own input.
class CheckMark extends HookWidget {
  const CheckMark({
    required this.value,
    this.mixed = false,
    this.touch = const ControlTouch(reach: 0, press: 0, ring: false),
    this.color,
    this.tickColor,
    this.size = 20,
    super.key,
  });

  final bool value;
  final bool mixed;
  final ControlTouch touch;
  final Color? color;
  final Color? tickColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final filled = _useTile(
      context,
      shown: value || mixed,
      reached: touch.reach > 0,
      still: still,
    );
    final dash = useSpringTo(
      mixed ? 1 : 0,
      still: still,
      stiffness: 1100,
      damping: 60,
    );
    useListenable(Listenable.merge([filled.controller, dash.controller]));
    final fill = color ?? context.colors.brand;
    return Bone(
      radius: size * 0.3,
      child: CustomPaint(
        size: Size.square(size),
        painter: _CheckPainter(
          filled: filled.value,
          dash: dash.value,
          touch: touch,
          well: WellColors.of(context),
          color: fill,
          tick: tickColor ?? fill.readableOn(fill, contrast: 4.8),
          ring: context.colors.focusRing,
        ),
      ),
    );
  }
}

/// How much of the tile is there. It pops in with a little bounce, but going
/// away it only shrinks, because a bounce would show a speck of it again.
Spring _useTile(
  BuildContext context, {
  required bool shown,
  required bool reached,
  required bool still,
}) {
  final spring = useSpring(at: shown ? 1 : 0, still: still);
  final first = useRef(true);
  useEffect(() {
    if (first.value) {
      first.value = false;
      return null;
    }
    void start(Duration delay) => spring.to(
      shown ? 1 : 0,
      stiffness: shown ? 1100 : 1600,
      damping: shown ? 46 : 80,
      delay: delay,
    );
    if (still) {
      start(Duration.zero);
    } else {
      _CheckWave.join(context, reached: reached, start: start);
    }
    return null;
  }, [shown, still]);
  return spring;
}

/// Check marks that change in the same frame, such as after ticking the box
/// that stands for all of them. They follow each other, away from the one that
/// a person is on, so it shows what that one click did.
final class _CheckWave {
  static const _step = Duration(milliseconds: 35);

  /// A long list may not keep a person waiting.
  static const _longest = Duration(milliseconds: 240);

  static _CheckWave? _forming;

  final List<
    ({BuildContext context, bool reached, ValueChanged<Duration> start})
  >
  _marks = [];

  static void join(
    BuildContext context, {
    required bool reached,
    required ValueChanged<Duration> start,
  }) {
    var wave = _forming;
    if (wave == null) {
      wave = _forming = _CheckWave();
      WidgetsBinding.instance.addPostFrameCallback((_) => wave!._run());
    }
    wave._marks.add((context: context, reached: reached, start: start));
  }

  void _run() {
    _forming = null;
    final placed = [
      for (final mark in _marks)
        if (mark.context.mounted)
          if (mark.context.findRenderObject() case final RenderBox box
              when box.hasSize)
            (
              at: box.localToGlobal(Offset.zero),
              reached: mark.reached,
              start: mark.start,
            ),
    ];
    if (placed.isEmpty) return;
    final top = placed.reduce((a, b) => a.at.dy <= b.at.dy ? a : b);
    final origin = placed.where((mark) => mark.reached).firstOrNull ?? top;
    placed.sortBy<num>((mark) => (mark.at - origin.at).distance);
    final step = placed.length < 2
        ? Duration.zero
        : Duration(
            microseconds: min(
              _step.inMicroseconds,
              _longest.inMicroseconds ~/ (placed.length - 1),
            ),
          );
    for (final (index, mark) in placed.indexed) {
      mark.start(step * index);
    }
  }
}

final class _CheckPainter extends CustomPainter {
  const _CheckPainter({
    required this.filled,
    required this.dash,
    required this.touch,
    required this.well,
    required this.color,
    required this.tick,
    required this.ring,
  });

  final double filled;
  final double dash;
  final ControlTouch touch;
  final WellColors well;
  final Color color;
  final Color tick;
  final Color ring;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.width * 0.3),
    );
    paintWell(canvas, shape, colors: well, sunk: touch.reach, depth: 2);
    final amount = clampDouble(filled, 0, 1);
    if (amount > 0.01) {
      final tile = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: size.center(Offset.zero),
          width: size.width * filled,
          height: size.height * filled,
        ),
        Radius.circular(size.width * 0.3 * amount),
      );
      final lift = paintPiece(
        canvas,
        tile,
        color: color,
        popped: touch.popped * amount,
        pressed: touch.press,
      );
      canvas
        ..save()
        ..translate(0, lift);
      _drawTick(canvas, size, amount);
      canvas.restore();
    }
    if (touch.ring) paintRing(canvas, shape, ring, gap: 3);
  }

  void _drawTick(Canvas canvas, Size size, double amount) {
    Offset at(double x, double y) => Offset(size.width * x, size.height * y);
    // The tick is written after the tile is there.
    final written = clampDouble(amount * 2 - 1, 0, 1);
    // Round ends would draw a dot for a tick without any length.
    if (written == 0) return;
    final flat = clampDouble(dash, 0, 1);
    final start = Offset.lerp(at(0.27, 0.53), at(0.27, 0.5), flat)!;
    final corner = Offset.lerp(at(0.43, 0.68), at(0.5, 0.5), flat)!;
    final end = Offset.lerp(at(0.74, 0.34), at(0.73, 0.5), flat)!;
    final path = Path()
      ..moveTo(start.dx, start.dy)
      ..lineTo(corner.dx, corner.dy)
      ..lineTo(end.dx, end.dy);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * written),
      Paint()
        ..color = tick
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = size.width * 0.12,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => true;
}
