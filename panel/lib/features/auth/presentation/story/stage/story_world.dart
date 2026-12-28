part of "../story.dart";

/// Everything the story draws its world with. It is painted once.
@riverpod
Future<Pixels> storyPixels(Ref ref) async {
  final pixels = await Pixels.painted();
  ref.onDispose(pixels.dispose);
  return pixels;
}

/// The clock of the story, which starts again whenever the page opens.
@riverpod
StoryClock storyClock(Ref ref) {
  final clock = StoryClock();
  ref.onDispose(clock.dispose);
  return clock;
}

/// The world of the story, as [clock] tells it. What matters stays inside
/// [stage]; around that the world goes on, and melts into the page.
class StoryWorld extends HookWidget {
  const StoryWorld({
    required this.pixels,
    required this.clock,
    required this.stage,
    required this.world,
    required this.words,
    super.key,
  });

  final Pixels pixels;
  final StoryClock clock;
  final Rect stage;

  /// How far the world goes, before nothing of it is left.
  final Rect world;

  /// On which side the words of the page are, which it melts towards.
  final AxisDirection words;

  @override
  Widget build(BuildContext context) {
    final easel = useMemoized(() => Easel(pixels), [pixels]);
    final scenes = useMemoized(() => <Tale, Scene>{}, [pixels]);
    final page = Surface.colorOf(context);
    return CustomPaint(
      foregroundPainter: _MeltPainter(
        page: page,
        stage: stage,
        world: world,
        words: words,
      ),
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _WorldPainter(
            easel: easel,
            sceneOf: (tale) => scenes[tale] ??= tale.scene(pixels),
            clock: clock,
            stage: stage,
            world: world,
            page: page,
            sharpness: MediaQuery.devicePixelRatioOf(context),
          ),
        ),
      ),
    );
  }
}

class _WorldPainter extends CustomPainter {
  _WorldPainter({
    required this.easel,
    required this.sceneOf,
    required this.clock,
    required this.stage,
    required this.world,
    required this.page,
    required this.sharpness,
  }) : super(repaint: clock);

  final Easel easel;
  final Scene Function(Tale tale) sceneOf;
  final StoryClock clock;
  final Rect stage;
  final Rect world;
  final Color page;
  final double sharpness;

  @override
  void paint(Canvas canvas, Size size) {
    if (world.isEmpty) return;
    canvas
      ..save()
      ..translate(world.left, world.top)
      ..clipRect(Offset.zero & world.size);
    if (sharpness >= 1.5) {
      _draw(canvas);
    } else {
      // Triangles have no soft edges of their own. On a screen with large
      // pixels it is drawn twice as large, and then made smaller.
      const larger = 2.0;
      final recorder = PictureRecorder();
      _draw(Canvas(recorder)..scale(larger));
      final drawn = recorder.endRecording();
      final whole = world.size * larger;
      final image = drawn.toImageSync(whole.width.ceil(), whole.height.ceil());
      canvas.drawImageRect(
        image,
        Offset.zero & whole,
        Offset.zero & world.size,
        Paint()..filterQuality = FilterQuality.medium,
      );
      image.dispose();
      drawn.dispose();
    }
    canvas.restore();
  }

  void _draw(Canvas canvas) {
    final tale = clock.tale;
    easel.draw(
      canvas,
      world.size,
      stage: stage.shift(-world.topLeft),
      scene: sceneOf(tale),
      take: clock.take,
      page: page,
    );
    void curtain(Curtain curtain, double time) {
      if (time < -curtain.closes || time > curtain.opens) return;
      curtain.draw(easel, canvas, world.size, time, page: page);
    }

    curtain(tale.curtain, clock.at - tale.ends);
    if (clock.before case final before?) curtain(before.curtain, clock.at);
  }

  @override
  bool shouldRepaint(_WorldPainter old) =>
      old.easel != easel ||
      old.clock != clock ||
      old.stage != stage ||
      old.world != world ||
      old.page != page ||
      old.sharpness != sharpness;
}

/// Lets the world end where the words of the page are: block by block, as a
/// world that is not loaded any further. Its other sides go on past the window.
///
/// A block is there or it is not. Going over into a light page by and by would
/// leave a grey haze behind the words.
class _MeltPainter extends CustomPainter {
  const _MeltPainter({
    required this.page,
    required this.stage,
    required this.world,
    required this.words,
  });

  final Color page;
  final Rect stage;
  final Rect world;
  final AxisDirection words;

  @override
  void paint(Canvas canvas, Size size) {
    if (world.isEmpty) return;
    final beside = words == AxisDirection.left;
    final block = (stage.shortestSide * 0.05).clamp(12.0, 34.0).roundToDouble();
    // How deep the ragged edge is, and how far the page goes on before it. It
    // stays clear of the words, which are right next to the stage.
    final deep = beside ? 3 : 4;
    final edge = beside
        ? max(world.left, stage.left - block * 0.4)
        : world.bottom - world.height * 0.2;
    final gone = Path()
      ..addRect(
        beside
            ? Rect.fromLTRB(world.left - 1, world.top, edge, world.bottom)
            : Rect.fromLTRB(
                world.left,
                edge + deep * block,
                world.right,
                world.bottom + 1,
              ),
      );
    final along = ((beside ? world.height : world.width) / block).ceil();
    for (var step = 0; step < deep; step++) {
      final share = Curves.easeInOut.transform((step + 0.5) / deep);
      for (var place = 0; place < along; place++) {
        final dice = _dice(step, place, 5) * 0.7 + _dice(0, place, 6) * 0.3;
        if ((beside ? dice : 1 - dice) < share == beside) continue;
        gone.addRect(
          beside
              ? Rect.fromLTWH(
                  edge + step * block,
                  world.top + place * block,
                  block,
                  block,
                )
              : Rect.fromLTWH(
                  world.left + place * block,
                  edge + step * block,
                  block,
                  block,
                ),
        );
      }
    }
    canvas.drawPath(
      gone,
      Paint()
        ..color = page
        ..isAntiAlias = false,
    );
  }

  @override
  bool shouldRepaint(_MeltPainter old) =>
      old.page != page ||
      old.stage != stage ||
      old.world != world ||
      old.words != words;
}
