import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

void main() {
  const card = Rect.fromLTWH(0, 0, 200, 50);

  /// How far down the outline is at [x].
  double depthAt(ShapeBorder outline, double x, {Rect box = card}) {
    final path = outline.getOuterPath(box);
    for (var y = 0.0; y < box.height; y += 0.25) {
      if (path.contains(box.topLeft + Offset(x, y))) return y;
    }
    return box.height;
  }

  test("a container without steps is a plain rounded box", () {
    const outline = PresentationOutline();

    expect(outline.getOuterPath(card).getBounds(), card);
    expect(depthAt(outline, 100), 0);
    expect(depthAt(outline, 1), greaterThan(3));
  });

  test("a bite is a half circle out of the edge at its own place", () {
    final ticket = PresentationOutline(
      shape: _top([_run(_pixels(43)), _bite(7), _run(_rest)]),
    );

    expect(depthAt(ticket, 50), closeTo(7, 0.5));
    expect(depthAt(ticket, 41), 0);
    expect(depthAt(ticket, 59), 0);
    // A wider box keeps the hole where it is.
    const wide = Rect.fromLTWH(0, 0, 600, 50);
    expect(depthAt(ticket, 50, box: wide), closeTo(7, 0.5));
    expect(depthAt(ticket, 300, box: wide), 0);
  });

  test("a share follows the width until it is as long as it may be", () {
    final tab = PresentationOutline(
      shape: _top([
        _run(_share(0.4, atMost: 120)),
        _run(_pixels(20), depth: 8, smooth: true),
        _run(_rest, depth: 8),
      ]),
    );

    expect(depthAt(tab, 75), 0);
    expect(depthAt(tab, 105), 8);
    const wide = Rect.fromLTWH(0, 0, 600, 50);
    expect(depthAt(tab, 118, box: wide), 0);
    expect(depthAt(tab, 145, box: wide), 8);
  });

  test("a repeat fits whole copies into any width", () {
    final wave = PresentationOutline(
      shape: _top([
        skir.PresentationEdgeStep.createRepeat(
          every: 40,
          steps: [
            _run(_rest, depth: 4, smooth: true),
            _run(_rest, smooth: true),
          ],
        ),
      ]),
    );

    for (final width in [160.0, 175.0, 610.0]) {
      final box = Rect.fromLTWH(0, 0, width, 50);
      final copy = width / (width / 40).round();
      final middle = (width / copy / 2).floor() * copy;
      expect(depthAt(wave, middle, box: box), closeTo(0, 0.3));
      expect(depthAt(wave, middle + copy / 2, box: box), closeTo(4, 0.3));
    }
  });

  test("the bottom mirrors the top and right to left mirrors both", () {
    final outline = PresentationOutline(
      shape: skir.PresentationShape(
        top: null,
        bottom: skir.PresentationEdge(
          steps: [_run(_pixels(43)), _bite(7), _run(_rest)],
        ),
      ),
    );

    expect(outline.getOuterPath(card).contains(const Offset(50, 45)), isFalse);
    expect(outline.getOuterPath(card).contains(const Offset(150, 45)), isTrue);
    final mirrored = outline.getOuterPath(
      card,
      textDirection: TextDirection.rtl,
    );
    expect(mirrored.contains(const Offset(150, 45)), isFalse);
    expect(mirrored.contains(const Offset(50, 45)), isTrue);
  });

  test("an edge that slants turns softly and flows on into its end", () {
    final slanted = skir.PresentationEdge(
      steps: [_run(_rest), _run(_pixels(24), depth: 15)],
    );
    final sign = PresentationOutline(
      shape: skir.PresentationShape(top: slanted, bottom: slanted),
    ).getOuterPath(card);
    final line = sign.computeMetrics().single;
    double turnAt(double along) {
      final before = line.getTangentForOffset(along - 0.5)!.vector.direction;
      final after = line.getTangentForOffset(along + 0.5)!.vector.direction;
      final turn = (after - before).abs();
      return turn > pi ? 2 * pi - turn : turn;
    }

    // Nowhere on its way does it turn a corner at once.
    for (var along = 1.0; along < line.length - 1; along += 0.25) {
      expect(turnAt(along), lessThan(0.35), reason: "$along");
    }
    expect(sign.contains(const Offset(199, 25)), isTrue);
    expect(sign.contains(const Offset(197, 11)), isFalse);
  });

  test("a slanted end that chooses comes to one clean point", () {
    final slanted = skir.PresentationEdge(
      steps: [_run(_rest), _run(_pixels(24), depth: 15)],
    );
    final path = PresentationOutline(
      shape: skir.PresentationShape(top: slanted, bottom: slanted),
      flow: ResourceFlow.chooses,
    ).getOuterPath(card);
    final line = path.computeMetrics().single;
    // The straight way from where it bends to the point.
    final along = [
      for (var at = 0.0; at < line.length; at += 0.5)
        line.getTangentForOffset(at)!,
    ];
    final slope = [
      for (final it in along)
        if (it.position.dx > 183 && it.position.dx < 195 && it.position.dy < 25)
          it.vector.direction,
    ];
    expect(slope, isNotEmpty);
    expect(slope.reduce(max) - slope.reduce(min), lessThan(0.02));
  });

  test("a ring goes along the outline and not along that of a larger box", () {
    final ticket = PresentationOutline(
      shape: _top([_run(_pixels(43)), _bite(7), _run(_rest)]),
      side: const BorderSide(
        width: 2.5,
        strokeAlign: BorderSide.strokeAlignOutside,
      ),
    );
    void ring(Canvas canvas) => ticket.paint(canvas, card);

    expect(
      ring,
      paints..path(
        includes: const [Offset(41, 1), Offset(59, 1), Offset(50, 8)],
        excludes: const [Offset(50, 6), Offset(44, 1), Offset(56, 1)],
      ),
    );
  });

  test("steps never leave the box or close it, however small that is", () {
    final deep = [
      _run(_pixels(300)),
      _run(_pixels(20), depth: 40),
      _bite(30),
      _run(_rest, depth: 40),
    ];
    final outline = PresentationOutline(
      shape: skir.PresentationShape(
        top: skir.PresentationEdge(steps: deep),
        bottom: skir.PresentationEdge(steps: deep),
      ),
    );

    for (final flow in ResourceFlow.values) {
      for (final size in [
        const Size(50, 50),
        const Size(200, 50),
        const Size(12, 8),
        const Size(900, 300),
      ]) {
        final box = Offset.zero & size;
        final path = PresentationOutline(
          shape: outline.shape,
          flow: flow,
        ).getOuterPath(box);
        final bounds = path.getBounds();
        expect(box.inflate(0.6).contains(bounds.topLeft), isTrue);
        expect(box.inflate(0.6).contains(bounds.bottomRight), isTrue);
        expect(path.contains(box.center), isTrue, reason: "$flow in $size");
      }
    }
  });

  test("an end follows the lines, whatever the top looks like", () {
    final lowered = _top([_run(_pixels(0), depth: 8), _run(_rest, depth: 8)]);
    double right(ResourceFlow flow, double y) {
      final path = PresentationOutline(
        shape: lowered,
        flow: flow,
      ).getOuterPath(card);
      for (var x = 199.75; x > 0; x -= 0.25) {
        if (path.contains(Offset(x, y))) return x;
      }
      return 0;
    }

    // The point is in the middle of what is left of the end.
    expect(right(ResourceFlow.chooses, 29), greaterThan(198));
    expect(right(ResourceFlow.chooses, 12), lessThan(192));
    expect(right(ResourceFlow.goesOn, 25), greaterThan(199));
  });
}

skir.PresentationShape _top(List<skir.PresentationEdgeStep> steps) =>
    skir.PresentationShape(
      top: skir.PresentationEdge(steps: steps),
      bottom: null,
    );

skir.PresentationEdgeStep _run(
  skir.PresentationEdgeLength length, {
  double depth = 0,
  bool smooth = false,
}) => skir.PresentationEdgeStep.createRun(
  length: length,
  depth: depth,
  smooth: smooth,
);

skir.PresentationEdgeStep _bite(double radius) =>
    skir.PresentationEdgeStep.createBite(radius: radius);

skir.PresentationEdgeLength _pixels(double length) =>
    skir.PresentationEdgeLength.wrapPixels(length);

skir.PresentationEdgeLength _share(double of, {double? atMost}) =>
    skir.PresentationEdgeLength.createShare(of: of, atMost: atMost);

final _rest = skir.PresentationEdgeLength.wrapRest(1);
