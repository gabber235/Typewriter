part of "desk.dart";

/// The front of the machine, with a lamp for every service.
class _LampBoard extends StatelessWidget {
  const _LampBoard(this.services, {required this.amount, required this.online});

  final List<DeskLamp> services;
  final int amount;
  final int online;

  /// What the words need beside the lamps.
  static const _words = 96.0;
  static const _widest = 360.0;

  String get _about {
    const service =
        "A service is a program that connects to Typewriter, like a Minecraft server.";
    if (amount == 0) {
      return "$service Open Services to connect a server.";
    }
    final dark = [
      for (final service in services)
        if (!service.on) service.name,
    ];
    return dark.isEmpty
        ? service
        : "$service ${_someOf(dark)} ${dark.length == 1 ? "is" : "are"} offline.";
  }

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    final spacing = context.spacing;
    return _Explained(
      says: switch (amount) {
        0 => "No services.",
        1 => online == 1 ? "1 service online." : "1 service offline.",
        _ => "${_amount(online)} of ${_amount(amount)} services online.",
      },
      about: _about,
      child: Bone.ground(
        radius: context.shapes.large,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: spacing.space4,
            vertical: spacing.space2,
          ),
          decoration: BoxDecoration(
            gradient: _DeskColors.machine,
            borderRadius: context.shapes.largeBorderRadius,
            boxShadow: _DeskColors.lift,
          ),
          child: LayoutBuilder(
            builder: (context, place) => Row(
              spacing: spacing.space3,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: _amount(online),
                                style: texts.headlineMedium?.copyWith(
                                  color: _DeskColors.onBlue,
                                ),
                              ),
                              if (amount > 0)
                                TextSpan(
                                  text: " of ${_amount(amount)}",
                                  style: texts.titleMedium?.copyWith(
                                    color: _DeskColors.onBlue,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      Text(
                        amount == 0 ? "no services yet" : "services online",
                        style: texts.labelMedium?.strong.copyWith(
                          color: _DeskColors.onBlue,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: _DeskColors.navy,
                    borderRadius: context.shapes.mediumBorderRadius,
                  ),
                  child: _Lamps(
                    lamps: [for (final service in services) service.on],
                    amount: amount,
                    widest: (place.maxWidth - _words - spacing.space3 - 18)
                        .clamp(60, _widest),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A lamp for every service, smaller the more there are. Past what fits, they
/// stand for their share.
class _Lamps extends StatelessWidget {
  const _Lamps({
    required this.lamps,
    required this.amount,
    required this.widest,
  });

  final List<bool> lamps;
  final int amount;
  final double widest;

  static const _high = 48.0;
  static const _mostRows = 6;
  static const _largest = 34.0;

  /// The places for lamps while there is no service.
  static const _empty = 5;

  static double _cellOf(int rows) => min(_largest, _high / rows);

  @override
  Widget build(BuildContext context) {
    final wanted = amount == 0 ? _empty : amount;
    var rows = 1;
    while (rows < _mostRows && rows * (widest ~/ _cellOf(rows)) < wanted) {
      rows++;
    }
    final cell = _cellOf(rows);
    final fits = widest ~/ cell;
    final columns = min(fits, (wanted / rows).ceil());
    return RepaintBoundary(
      child: CustomPaint(
        size: Size(columns * cell, _high),
        painter: _LampPainter(
          _shareOf(lamps, min(wanted, rows * columns)),
          columns: columns,
          cell: cell,
        ),
      ),
    );
  }
}

/// All [lamps] when there is a place for each. Else as many of the [places] are
/// dark as is their share, and at least one when any is.
List<bool> _shareOf(List<bool> lamps, int places) {
  if (lamps.length <= places) {
    return [...lamps, ...List.filled(places - lamps.length, false)];
  }
  final off = lamps.where((on) => !on).length;
  final dark = off == lamps.length
      ? places
      : min(places - 1, (off * places / lamps.length).ceil());
  // Anywhere, yet always at the same places.
  final order = List.generate(places, (place) => place)..shuffle(Random(7));
  final out = order.take(dark).toSet();
  return [for (var place = 0; place < places; place++) !out.contains(place)];
}

class _LampPainter extends CustomPainter {
  const _LampPainter(this.lamps, {required this.columns, required this.cell});

  final List<bool> lamps;
  final int columns;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    final rows = (lamps.length / columns).ceil();
    final top = (size.height - rows * cell) / 2;
    for (final (index, on) in lamps.indexed) {
      _paintLamp(
        canvas,
        Offset(
          (index % columns + 0.5) * cell,
          top + (index ~/ columns + 0.5) * cell,
        ),
        cell * 0.33,
        on: on,
      );
    }
  }

  @override
  bool shouldRepaint(_LampPainter old) =>
      columns != old.columns ||
      cell != old.cell ||
      !listEquals(lamps, old.lamps);
}

void _paintLamp(Canvas canvas, Offset at, double radius, {required bool on}) {
  if (on) {
    canvas.drawCircle(
      at,
      radius * 1.5,
      Paint()
        ..color = _DeskColors.glow
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.7),
    );
  }
  canvas.drawCircle(
    at,
    radius,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.3, -0.4),
        colors: on ? _DeskColors.lit : _DeskColors.dark,
      ).createShader(Rect.fromCircle(center: at, radius: radius)),
  );
}
