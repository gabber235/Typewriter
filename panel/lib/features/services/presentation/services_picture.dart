import "package:typewriter_panel/typewriter_panel.dart";

/// How the kinds of services belong together, with one of them lit: a realm on
/// its host sends pages to the engines on two other hosts, where the players
/// are, and a program of somebody else connects to it.
class ServicesPicture extends HookWidget {
  const ServicesPicture({required this.lit, super.key});

  final ServiceKind lit;

  /// One page from the realm to an engine and the rest until the next.
  static const _round = Duration(milliseconds: 3600);

  /// A moment in which everything can be seen, for reduced motion.
  static const _moment = 0.34;

  static const _home = Rect.fromLTWH(86, 30, 98, 92);
  static const _servers = [
    Rect.fromLTWH(222, 13, 82, 58),
    Rect.fromLTWH(222, 81, 82, 58),
  ];
  static const _program = Rect.fromLTWH(16, 57, 36, 36);

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final time = useAnimationController(duration: _round);
    useEffect(() {
      still ? time.value = _moment : unawaited(time.repeat());
      return null;
    }, [still]);
    bool on(ServiceKind kind) => kind == lit;

    Widget at(Rect rect, Widget child) =>
        Positioned.fromRect(rect: rect, child: child);
    return RepaintBoundary(
      child: Stack(
        children: [
          Positioned.fill(
            child: TweenAnimationBuilder(
              tween: Tween<double>(end: on(ServiceKind.realm) ? 1 : 0),
              duration: _Lit.duration(context),
              builder: (context, realm, _) => TweenAnimationBuilder(
                tween: Tween<double>(end: on(ServiceKind.other) ? 1 : 0),
                duration: _Lit.duration(context),
                builder: (context, other, _) => CustomPaint(
                  painter: _WaysPainter(
                    time: time,
                    realm: realm,
                    other: other,
                    line: context.colors.contentSecondary,
                    page: ServiceKind.realm.color,
                    paper: context.colors.surfaceRaised,
                    program: ServiceKind.other.color,
                  ),
                ),
              ),
            ),
          ),
          at(
            _program,
            _Lit(
              on: on(ServiceKind.other),
              child: const ServiceKindMark(ServiceKind.other, size: 36),
            ),
          ),
          for (final (index, rect) in [_home, ..._servers].indexed)
            at(
              rect,
              _Machine(lit: on(ServiceKind.host), time: time, offset: index),
            ),
          at(
            Rect.fromCenter(
              center: _home.center - const Offset(0, 7),
              width: 44,
              height: 44,
            ),
            _Lit(
              on: on(ServiceKind.realm),
              child: const ServiceKindMark(ServiceKind.realm, size: 44),
            ),
          ),
          for (final (index, rect) in _servers.indexed) ...[
            at(
              Rect.fromLTWH(rect.left + 10, rect.top + 9, 28, 28),
              _Lit(
                on: on(ServiceKind.engine),
                child: const ServiceKindMark(ServiceKind.engine, size: 28),
              ),
            ),
            at(
              Rect.fromLTWH(rect.left + 43, rect.top + 5, 32, 34),
              _Lit(
                on: on(ServiceKind.engine),
                child: CustomPaint(
                  painter: _PlayersPainter(
                    time: time,
                    offset: index * 0.37,
                    shirts: index == 0
                        ? const [Color(0xFF3E9AA8), Color(0xFFB4693C)]
                        : const [Color(0xFF7A63B8), Color(0xFF5E9147)],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A part of the picture that steps forward while it is [on].
class _Lit extends StatelessWidget {
  const _Lit({required this.on, required this.child});

  final bool on;
  final Widget child;

  static Duration duration(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 320);

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: on ? 1 : 0.34,
    duration: duration(context),
    curve: Curves.easeInOut,
    child: AnimatedScale(
      scale: on ? 1.08 : 1,
      duration: duration(context),
      curve: Curves.easeOutBack,
      child: child,
    ),
  );
}

/// A machine with its lights below what runs on it.
class _Machine extends StatelessWidget {
  const _Machine({required this.lit, required this.time, required this.offset});

  final bool lit;
  final Animation<double> time;
  final int offset;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(end: lit ? 1 : 0),
    duration: _Lit.duration(context),
    curve: Curves.easeInOut,
    builder: (context, lit, _) => CustomPaint(
      painter: _MachinePainter(
        time: time,
        offset: offset,
        lit: lit,
        plain: context.colors.surfaceEmphasized,
        color: ServiceKind.host.color,
        light: context.colors.online,
        line: context.colors.contentSecondary,
      ),
    ),
  );
}

class _MachinePainter extends CustomPainter {
  _MachinePainter({
    required this.time,
    required this.offset,
    required this.lit,
    required this.plain,
    required this.color,
    required this.light,
    required this.line,
  }) : super(repaint: time);

  final Animation<double> time;
  final int offset;
  final double lit;
  final Color plain;
  final Color color;
  final Color light;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(11)),
      Paint()
        ..color = Color.alphaBlend(color.withValues(alpha: 0.42 * lit), plain),
    );
    final y = size.height - 9;
    for (var lamp = 0; lamp < 3; lamp++) {
      final beat = sin((time.value * 2 + lamp * 0.29 + offset * 0.41) * 2 * pi);
      canvas.drawCircle(
        Offset(12 + lamp * 7, y),
        1.8,
        Paint()
          ..color = light.withValues(
            alpha: (0.3 + 0.55 * lit) * (0.7 + 0.3 * beat),
          ),
      );
    }
    canvas.drawLine(
      Offset(size.width - 30, y),
      Offset(size.width - 12, y),
      Paint()
        ..color = line.withValues(alpha: 0.22 + 0.3 * lit)
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_MachinePainter old) =>
      old.lit != lit ||
      old.plain != plain ||
      old.light != light ||
      old.line != line;
}

/// The lines between the machines, and what goes along them.
class _WaysPainter extends CustomPainter {
  _WaysPainter({
    required this.time,
    required this.realm,
    required this.other,
    required this.line,
    required this.page,
    required this.paper,
    required this.program,
  }) : super(repaint: time);

  final Animation<double> time;

  /// How lit the realm and the program are.
  final double realm;
  final double other;
  final Color line;
  final Color page;
  final Color paper;
  final Color program;

  static final _ways = [
    for (final server in ServicesPicture._servers)
      roundedPath([
        ServicesPicture._home.centerRight,
        Offset(203, ServicesPicture._home.center.dy),
        Offset(203, server.center.dy),
        server.centerLeft,
      ], radius: 10),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final (index, way) in _ways.indexed) {
      canvas.drawPath(
        way,
        stroke
          ..color = Color.lerp(
            line.withValues(alpha: 0.22),
            page.withValues(alpha: 0.7),
            realm,
          )!,
      );
      final metric = way.computeMetrics().single;
      final along = ((time.value + index * 0.5) % 1) / 0.62;
      if (along >= 1) continue;
      final here = metric.getTangentForOffset(
        metric.length * Curves.easeInOutSine.transform(along),
      )!;
      _page(canvas, here.position, min(1, min(along, 1 - along) * 7));
    }

    final from = ServicesPicture._program.centerRight + const Offset(5, 0);
    final to = ServicesPicture._home.centerLeft - const Offset(4, 0);
    const dots = 5;
    for (var dot = 0; dot < dots; dot++) {
      final share = dot / (dots - 1);
      // Something runs back and forth: it asks and it is answered.
      final at = 0.5 - 0.5 * cos(time.value * 4 * pi);
      final near = max(0.0, 1 - (share - at).abs() * 3);
      canvas.drawCircle(
        Offset.lerp(from, to, share)!,
        1.6 + 1.2 * near * other,
        Paint()
          ..color = Color.lerp(
            line.withValues(alpha: 0.3),
            program.withValues(alpha: 0.5 + 0.5 * near),
            other,
          )!,
      );
    }
  }

  void _page(Canvas canvas, Offset at, double presence) {
    final strong = presence * (0.4 + 0.6 * realm);
    final sheet = Rect.fromCenter(center: at, width: 11, height: 14);
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(sheet, const Radius.circular(2.5)),
        Paint()..color = paper.withValues(alpha: presence),
      )
      ..drawRRect(
        RRect.fromRectAndRadius(sheet, const Radius.circular(2.5)),
        Paint()..color = page.withValues(alpha: strong),
      );
    for (var row = 0; row < 3; row++) {
      final y = sheet.top + 4 + row * 3;
      canvas.drawLine(
        Offset(sheet.left + 2.5, y),
        Offset(sheet.right - (row == 2 ? 5 : 2.5), y),
        Paint()
          ..color = paper.withValues(alpha: strong)
          ..strokeWidth = 1.2,
      );
    }
  }

  @override
  bool shouldRepaint(_WaysPainter old) =>
      old.realm != realm ||
      old.other != other ||
      old.line != line ||
      old.paper != paper;
}

/// Two players who hop about on a server.
class _PlayersPainter extends CustomPainter {
  _PlayersPainter({
    required this.time,
    required this.offset,
    required this.shirts,
  }) : super(repaint: time);

  final Animation<double> time;
  final double offset;
  final List<Color> shirts;

  static const _skin = [Color(0xFFD9A47C), Color(0xFF9C6B4A)];
  static const _hair = [Color(0xFF4A3223), Color(0xFF231A16)];

  @override
  void paint(Canvas canvas, Size size) {
    for (final (index, shirt) in shirts.indexed) {
      final beat = (time.value * 2 + offset + index * 0.45) % 1;
      final hop = beat < 0.36 ? sin(beat / 0.36 * pi) * 5 : 0.0;
      final feet = Offset(8.0 + index * 16, size.height - 2 - hop);
      void block(
        double left,
        double top,
        double width,
        double height,
        Color c,
      ) => canvas.drawRect(
        Rect.fromLTWH(feet.dx + left, feet.dy + top, width, height),
        Paint()..color = c,
      );
      block(-4, -7, 3.6, 7, const Color(0xFF3B4C7A));
      block(0.4, -7, 3.6, 7, const Color(0xFF3B4C7A));
      block(-4, -16, 8, 9, shirt);
      block(-6.4, -16, 2.4, 8, _skin[index]);
      block(4, -16, 2.4, 8, _skin[index]);
      block(-5, -26, 10, 10, _skin[index]);
      block(-5, -26, 10, 3, _hair[index]);
      block(-3, -21.5, 2, 2, const Color(0xFF26303F));
      block(1, -21.5, 2, 2, const Color(0xFF26303F));
    }
  }

  @override
  bool shouldRepaint(_PlayersPainter old) => old.shirts != shirts;
}
