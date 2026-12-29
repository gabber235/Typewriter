part of "desk.dart";

/// The hosts as machines on top of each other, with the realms as books on
/// them.
class _RealmRack extends StatelessWidget {
  const _RealmRack(this.hosts, {required this.amount, required this.realms});

  final List<DeskLamp> hosts;
  final int amount;
  final int realms;

  String get _about {
    if (amount == 0) {
      return "A realm is a world of stories to work in. It runs on a host, "
          "which is a server you connect";
    }
    final dark = [
      for (final host in hosts)
        if (!host.on) host.name,
    ];
    final books = "Every book is a realm, a world of stories to work in";
    return dark.isEmpty
        ? "$books. The hosts below run them"
        : "$books. ${_someOf(dark)} below ${dark.length == 1 ? "does" : "do"} "
              "not answer";
  }

  @override
  Widget build(BuildContext context) => _Explained(
    says: amount == 0
        ? "${_countOf(realms, "realm")} and no host yet"
        : "${_countOf(realms, "realm")} on ${_countOf(amount, "host")}",
    about: _about,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: context.spacing.space3,
      children: [
        Bone(
          radius: context.shapes.small,
          child: RepaintBoundary(
            child: CustomPaint(
              size: const Size(_RackPainter.wide, _RackPainter.highest),
              painter: _RackPainter(
                _shareOf([
                  for (final host in hosts) host.on,
                ], min(amount, _RackPainter.most)),
                realms: realms,
              ),
            ),
          ),
        ),
        Flexible(
          child: _Words(
            _amount(realms),
            realms == 1 ? "realm" : "realms",
            amount == 0 ? "and no host yet" : "on ${_countOf(amount, "host")}",
          ),
        ),
      ],
    ),
  );
}

class _RackPainter extends CustomPainter {
  const _RackPainter(this.hosts, {required this.realms});

  final List<bool> hosts;
  final int realms;

  static const wide = 92.0;
  static const highest = _machines + 40;
  static const _machines = 88.0;

  /// Few hosts are thick, many are thin, and a crowd stands in towers.
  static const _thick = 5;
  static const _inTower = 12;
  static const _towers = 3;
  static const most = _inTower * _towers;

  static const _bookHeights = [
    38.0, 32.0, 36.0, 34.0, 39.0, 31.0, 37.0, 33.0, 38.0, 35.0, //
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final top = hosts.isEmpty ? _shelf(canvas, size) : _stack(canvas, size);
    _books(canvas, top);
  }

  double _shelf(Canvas canvas, Size size) {
    final board = Rect.fromLTWH(0, size.height - 9, size.width, 8);
    _machine(canvas, board, 4);
    return board.top;
  }

  double _stack(Canvas canvas, Size size) {
    final thick = hosts.length <= _thick;
    final towers = (hosts.length / _inTower).ceil();
    final inTower = (hosts.length / towers).ceil();
    final gap = thick ? 2.5 : 1.6;
    final high = thick ? 15.0 : _machines / max(inTower, 7) - gap;
    final broad = (size.width - (towers - 1) * 3) / towers;
    for (final (index, on) in hosts.indexed) {
      final level = index % inTower;
      final body = Rect.fromLTWH(
        index ~/ inTower * (broad + 3),
        size.height - (level + 1) * (high + gap),
        broad,
        high,
      );
      _machine(canvas, body, thick ? 4 : 2);
      final lamp = thick ? 3.0 : min(2.0, high * 0.3);
      _paintLamp(
        canvas,
        Offset(body.left + 4 + lamp, body.center.dy),
        lamp,
        on: on,
      );
      final slit = Size(towers > 1 ? 4 : 6, min(3, high * 0.25));
      for (var number = 0; number < (towers > 1 ? 2 : 4); number++) {
        canvas.drawRect(
          Rect.fromLTWH(
            body.right - 5 - slit.width - number * (slit.width + 2.5),
            body.center.dy - slit.height / 2,
            slit.width,
            slit.height,
          ),
          Paint()..color = _DeskColors.navy,
        );
      }
    }
    return size.height - inTower * (high + gap);
  }

  void _machine(Canvas canvas, Rect body, double corner) => canvas.drawRRect(
    RRect.fromRectAndRadius(body, Radius.circular(corner)),
    Paint()..shader = _DeskColors.steel.createShader(body),
  );

  void _books(Canvas canvas, double floor) {
    final amount = min(realms, _DeskColors.books.length);
    if (amount == 0) return;
    // The last of a few leans against the others.
    final leans = amount > 1 && amount < 6;
    final broad = min(15.0, (wide - 16) / amount - 1.5);
    for (var index = 0; index < amount; index++) {
      final color = _DeskColors.books[index];
      final high = _bookHeights[index];
      final leaning = leans && index == amount - 1;
      canvas
        ..save()
        ..translate(8 + index * (broad + 1.5) + (leaning ? 8 : 0), floor);
      if (leaning) canvas.rotate(-0.2);
      final body = Rect.fromLTWH(0, -high, broad, high);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          body,
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        ),
        Paint()
          ..shader = LinearGradient(
            colors: [
              Color.lerp(color, _DeskColors.light, 0.25)!,
              color,
              Color.lerp(color, _DeskColors.shade, 0.25)!,
            ],
          ).createShader(body),
      );
      for (final band in const [-3.5, 3.5]) {
        canvas.drawRect(
          Rect.fromLTWH(0, -high / 2 + band - 1, broad, 2),
          Paint()..color = _DeskColors.band,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RackPainter old) =>
      realms != old.realms || !listEquals(hosts, old.hosts);
}
