import "package:typewriter_panel/features/auth/presentation/story/world/director.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/pixels.dart";
import "package:typewriter_panel/features/auth/presentation/story/world/world_painter.dart";
import "package:typewriter_panel/typewriter_panel.dart";

part "story_world.g.dart";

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
    final picture = useMemoized(() => WorldPicture(pixels), [pixels]);
    return CustomPaint(
      foregroundPainter: _MeltPainter(
        page: Surface.colorOf(context),
        stage: stage,
        world: world,
        words: words,
      ),
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _WorldPainter(
            picture: picture,
            clock: clock,
            stage: stage,
            world: world,
            sharpness: MediaQuery.devicePixelRatioOf(context),
          ),
        ),
      ),
    );
  }
}

class _WorldPainter extends CustomPainter {
  _WorldPainter({
    required this.picture,
    required this.clock,
    required this.stage,
    required this.world,
    required this.sharpness,
  }) : super(repaint: clock);

  final WorldPicture picture;
  final StoryClock clock;
  final Rect stage;
  final Rect world;
  final double sharpness;

  @override
  void paint(Canvas canvas, Size size) {
    if (world.isEmpty) return;
    canvas
      ..save()
      ..translate(world.left, world.top);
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

  void _draw(Canvas canvas) => picture.draw(
    canvas,
    world.size,
    stage: stage.shift(-world.topLeft),
    bars: Director.barsAt(clock.at),
    t: clock.at,
    life: clock.life,
    chosen: clock.chosen,
  );

  @override
  bool shouldRepaint(_WorldPainter old) =>
      old.picture != picture ||
      old.clock != clock ||
      old.stage != stage ||
      old.world != world ||
      old.sharpness != sharpness;
}

/// Lets the world go over into the page where the words are, so it has no edge.
/// On its other sides it goes on past the window.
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

  static const _steps = 10;

  @override
  void paint(Canvas canvas, Size size) {
    if (world.isEmpty) return;
    final beside = words == AxisDirection.left;
    final over = beside
        ? Rect.fromLTRB(
            world.left,
            world.top,
            stage.left + stage.width * 0.12,
            world.bottom,
          )
        : Rect.fromLTRB(
            world.left,
            world.bottom - world.height * 0.24,
            world.right,
            world.bottom,
          );
    canvas.drawRect(
      // A little further, for what is drawn past the end of the world.
      over.inflate(1),
      Paint()
        ..shader = LinearGradient(
          begin: beside ? Alignment.centerLeft : Alignment.bottomCenter,
          end: beside ? Alignment.centerRight : Alignment.topCenter,
          colors: [
            for (var i = 0; i <= _steps; i++)
              page.withValues(
                alpha: 1 - Curves.easeInOut.transform(i / _steps),
              ),
          ],
          stops: [for (var i = 0; i <= _steps; i++) i / _steps],
        ).createShader(over),
    );
  }

  @override
  bool shouldRepaint(_MeltPainter old) =>
      old.page != page ||
      old.stage != stage ||
      old.world != world ||
      old.words != words;
}
