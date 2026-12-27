import "package:typewriter_panel/typewriter_panel.dart";

/// Stands where something is still loading, in the shape it will have.
///
/// One light runs over the whole window, so every box on it is lit by the same
/// one, wherever it stands. The first moment shows nothing, since most things
/// load faster than anyone can look. Without a ticker or with reduced motion
/// the box stays still, which [Ghost] uses to show what is not there.
class ShimmerBox extends HookWidget {
  const ShimmerBox({this.width, this.height, this.radius, super.key})
    : _line = false,
      style = null;

  const ShimmerBox.circle(double size, {super.key})
    : width = size,
      height = size,
      radius = size / 2,
      _line = false,
      style = null;

  /// A line of text in [style], as high as the text that takes its place.
  const ShimmerBox.line({this.width, this.style, super.key})
    : height = null,
      radius = null,
      _line = true;

  final double? width;
  final double? height;

  /// How round its corners are, or null for those of a control.
  final double? radius;
  final TextStyle? style;
  final bool _line;

  @override
  Widget build(BuildContext context) {
    final light = useShimmer();
    final ink = Surface.foregroundOf(context);
    var high = height;
    var inset = 0.0;
    if (_line) {
      final style = this.style ?? DefaultTextStyle.of(context).style;
      final letters = MediaQuery.textScalerOf(context)
          .scale(style.fontSize ?? 14);
      high = letters * (style.height ?? 1.3);
      inset = (high - letters * 0.72) / 2;
    }
    return ExcludeSemantics(
      child: CustomPaint(
        painter: _ShimmerPainter(
          light: light,
          ink: ink,
          radius: radius ?? context.shapes.small,
          inset: inset,
        ),
        child: SizedBox(width: width, height: high),
      ),
    );
  }
}

/// Follows the light that runs over everything that is busy.
ShimmerLight useShimmer({bool active = true}) {
  final context = useContext();
  final still = !active || MediaQuery.disableAnimationsOf(context);
  final window = MediaQuery.sizeOf(context).width;
  final vsync = useSingleTickerProvider();
  final light = useMemoized(() => ShimmerLight._(context), [context])
    .._window = window;
  useEffect(() => light.dispose, [light]);
  useEffect(() {
    if (still) {
      light._rest();
      return null;
    }
    // The time of the frame, and not of this ticker, keeps all of them equal.
    final ticker = vsync.createTicker(
      (_) => light._moveTo(SchedulerBinding.instance.currentFrameTimeStamp),
    )..start();
    return ticker.dispose;
  }, [still, light]);
  return light;
}

/// Where the light that runs over the window is now.
final class ShimmerLight extends ChangeNotifier {
  ShimmerLight._(this._context);

  final BuildContext _context;
  double _window = 0;
  Duration? _since;
  Duration? _now;

  static const _round = Duration(milliseconds: 1900);
  static const _quiet = Duration(milliseconds: 120);
  static const _arrival = Duration(milliseconds: 260);
  static const _reach = 260.0;

  void _moveTo(Duration time) {
    _since ??= time;
    _now = time;
    notifyListeners();
  }

  void _rest() {
    _since = null;
    _now = null;
  }

  /// How much of what is busy shows already.
  double get presence => switch ((_since, _now)) {
    (final since?, final now?) => clampDouble(
      (now - since - _quiet).inMicroseconds / _arrival.inMicroseconds,
      0,
      1,
    ),
    _ => 1,
  };

  /// Paint in [ink] that is as strong as [rest] and gets as strong as [lit]
  /// where the light is.
  Paint paint(Color ink, {double rest = 0.07, double lit = 0.17}) {
    Color strong(double strength) =>
        ink.withValues(alpha: ink.a * strength * presence);
    final paint = Paint()..color = strong(rest);
    final now = _now;
    final box = _context.findRenderObject();
    if (now == null || box is! RenderBox || !box.attached) return paint;
    final round =
        now.inMicroseconds.remainder(_round.inMicroseconds) /
        _round.inMicroseconds;
    final middle =
        lerpDouble(
          -_reach,
          _window + _reach * 2,
          Curves.easeInOutSine.transform(round),
        )! -
        box.localToGlobal(Offset.zero).dx;
    final top = -box.localToGlobal(Offset.zero).dy;
    return paint
      // Its strength would dim the light a second time.
      ..color = ink.withValues(alpha: 1)
      ..shader =
          LinearGradient(
            colors: [strong(rest), strong(lit), strong(rest)],
            transform: const GradientRotation(0.35),
          ).createShader(
            Rect.fromLTRB(middle - _reach, top, middle + _reach, top + _reach),
          );
  }
}

final class _ShimmerPainter extends CustomPainter {
  _ShimmerPainter({
    required this.light,
    required this.ink,
    required this.radius,
    required this.inset,
  }) : super(repaint: light);

  final ShimmerLight light;
  final Color ink;
  final double radius;
  final double inset;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTRB(0, inset, size.width, size.height - inset),
      Radius.circular(radius),
    ),
    light.paint(ink),
  );

  @override
  bool shouldRepaint(_ShimmerPainter old) =>
      old.light != light ||
      old.ink != ink ||
      old.radius != radius ||
      old.inset != inset;
}

/// [count] times the same [row], each fainter than the one before, since nobody
/// knows yet how many there are.
class ShimmerRows extends StatelessWidget {
  const ShimmerRows({
    required this.row,
    this.count = 6,
    this.gap = 0,
    super.key,
  });

  final Widget row;
  final int count;
  final double gap;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: gap,
    children: [
      for (var index = 0; index < count; index++)
        Opacity(opacity: 1 - index / count, child: row),
    ],
  );
}

/// Fills its place with [child] from the top, and cuts off what does not fit.
class ShimmerFill extends StatelessWidget {
  const ShimmerFill({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: OverflowBox(
      alignment: Alignment.topCenter,
      maxHeight: double.infinity,
      child: child,
    ),
  );
}

/// Shows the shapes of [child] without their light: what could be here, but is
/// not. It fades out towards the bottom, and around the words in its middle.
class Ghost extends StatelessWidget {
  const Ghost({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final solid = context.colors.contentPrimary.withValues(alpha: 1);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: TickerMode(
          enabled: false,
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [solid, solid.withValues(alpha: 0)],
              stops: const [0, 0.75],
            ).createShader(bounds),
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) {
                final middle = Rect.fromCenter(
                  center: bounds.center,
                  width: 640,
                  height: 640,
                );
                return RadialGradient(
                  colors: [solid.withValues(alpha: 0), solid],
                  stops: const [0.55, 1],
                ).createShader(middle);
              },
              child: ShimmerFill(child: child),
            ),
          ),
        ),
      ),
    );
  }
}
