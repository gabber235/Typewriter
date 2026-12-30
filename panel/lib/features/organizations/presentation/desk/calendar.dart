part of "desk.dart";

/// How long the organization is there, with the stamp of its first day on it.
class _Founding extends StatelessWidget {
  const _Founding(this.founded);

  final DateTime founded;

  static const _size = Size(212, 164);

  @override
  Widget build(BuildContext context) {
    final day = founded.toLocal();
    final month = calendarMonthNames[day.month - 1];
    final days = max(0, clock.now().difference(founded).inDays);
    return _Explained(
      says: days == 0
          ? "Your organization started on ${day.day} $month ${day.year}. This is its first day."
          : "Your organization started on ${day.day} $month ${day.year}, "
                "${_countOf(days, "day")} ago.",
      about: "The calendar counts full days since your organization started.",
      child: _Drawn(
        child: SizedBox.fromSize(
          size: _size,
          child: Stack(
            children: [
              Positioned(
                left: 2,
                top: 9,
                child: _Crooked(-0.05, child: _Calendar(days)),
              ),
              Positioned(
                right: 2,
                bottom: 2,
                child: _Crooked(
                  0.16,
                  child: _Postmark(
                    "${day.day} ${month.substring(0, 3).toUpperCase()}",
                    "${day.year}",
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Calendar extends StatelessWidget {
  const _Calendar(this.days);

  final int days;

  static const _wide = 128.0;
  static const _high = 138.0;
  static const _head = 32.0;
  static const _corner = Radius.circular(10);

  Widget _sheet(Color color) => Container(
    width: _wide,
    height: _high,
    decoration: BoxDecoration(
      color: color,
      borderRadius: const BorderRadius.all(_corner),
      boxShadow: _DeskColors.lift,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (days > 1)
          Transform.translate(
            offset: const Offset(4, 6),
            child: _Crooked(0.06, child: _sheet(_DeskColors.paperLowest)),
          ),
        if (days > 0)
          Transform.translate(
            offset: const Offset(1, 3),
            child: _Crooked(0.025, child: _sheet(_DeskColors.paperBelow)),
          ),
        _sheet(_DeskColors.paper),
        Container(
          width: _wide,
          height: _head,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [_DeskColors.amber, _DeskColors.amberDeep],
            ),
            borderRadius: BorderRadius.vertical(top: _corner),
          ),
        ),
        for (final x in const [37.0, 81.0]) ...[
          Positioned(
            left: x,
            top: 12,
            child: const _Round(10, color: _DeskColors.navy),
          ),
          Positioned(
            left: x + 1.5,
            top: -8,
            child: Container(
              width: 7,
              height: 26,
              decoration: const BoxDecoration(
                gradient: _DeskColors.wire,
                borderRadius: BorderRadius.all(Radius.circular(3.5)),
              ),
            ),
          ),
        ],
        Positioned(
          left: 14,
          right: 14,
          top: _head,
          bottom: 0,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                height: 50,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    days == 0 ? "Day 1" : _amount(days),
                    style: texts.displayLarge?.copyWith(
                      fontSize: 44,
                      color: _DeskColors.ink,
                    ),
                  ),
                ),
              ),
              Text(
                switch (days) {
                  0 => "welcome!",
                  1 => "day together",
                  _ => "days together",
                },
                style: texts.labelSmall?.strong.copyWith(
                  color: _DeskColors.inkSoft,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Round extends StatelessWidget {
  const _Round(this.size, {required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _Postmark extends StatelessWidget {
  const _Postmark(this.day, this.year);

  final String day;
  final String year;

  static const _size = 94.0;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    final small = texts.labelSmall?.technical.strong.copyWith(
      height: 1.2,
      color: _DeskColors.stamp,
    );
    return CustomPaint(
      painter: const _Rings(),
      child: SizedBox.square(
        dimension: _size,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text("founded", style: small),
            Text(
              day,
              style: texts.titleMedium?.strong.copyWith(
                height: 1.2,
                color: _DeskColors.stamp,
              ),
            ),
            Text(year, style: small),
          ],
        ),
      ),
    );
  }
}

class _Rings extends CustomPainter {
  const _Rings();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 1;
    final line = Paint()
      ..color = _DeskColors.stamp
      ..style = PaintingStyle.stroke;
    canvas
      ..drawCircle(center, radius, Paint()..color = _DeskColors.seal)
      ..drawCircle(center, radius - 2, line..strokeWidth = 2.4)
      ..drawCircle(center, radius - 6.5, line..strokeWidth = 1.2);
  }

  @override
  bool shouldRepaint(_Rings old) => false;
}
