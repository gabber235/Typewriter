import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/support/ui/arrival_film.dart";

/// A page of dark bars on a white ground. What the page [before] shows lies
/// exactly between what the page after it shows, so a film tells them apart.
class StripedPage extends StatelessWidget {
  const StripedPage({required this.before, super.key});

  final bool before;

  static const bar = 10.0;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Bars(before: before),
    child: const SizedBox.expand(),
  );
}

class _Bars extends CustomPainter {
  const _Bars({required this.before});

  final bool before;

  @override
  void paint(Canvas canvas, Size size) {
    for (
      var top = before ? 0.0 : StripedPage.bar;
      top < size.height;
      top += StripedPage.bar * 2
    ) {
      canvas.drawRect(
        Rect.fromLTWH(0, top, size.width, StripedPage.bar),
        Paint()..color = Colors.black,
      );
    }
  }

  @override
  bool shouldRepaint(_Bars old) => old.before != before;
}

/// Tells when two [StripedPage]s were on top of each other.
extension StripedPagesFilm on ArrivalFilm {
  /// The frames in which some place of [area] shows both pages clearly enough
  /// to read, so neither of them can be.
  List<int> mixedIn(Rect area) => [
    for (var frame = 0; frame < length; frame++)
      if (_mixes(frame, area)) frame,
  ];

  bool _mixes(int frame, Rect area) {
    const bar = StripedPage.bar;
    bool reads(double x, double y) => lightAt(frame, Offset(x, y)) < 215;
    for (var y = area.top + bar / 2; y + bar < area.bottom; y += bar) {
      for (var x = area.left + 4; x < area.right; x += 8) {
        if (reads(x, y) && reads(x, y + bar)) return true;
      }
    }
    return false;
  }
}
