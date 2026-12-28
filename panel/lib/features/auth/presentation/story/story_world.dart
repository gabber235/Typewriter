import "package:typewriter_panel/typewriter_panel.dart";

part "story_world.g.dart";

/// The drawing of the small world with all its scenes. `tools/story_world`
/// makes the file.
@riverpod
Future<LottieComposition> storyWorldFile(Ref ref) async =>
    LottieComposition.fromByteData(
      await rootBundle.load("assets/story_world.json"),
    );

/// The clock of the story, which starts again whenever the page opens.
@riverpod
StoryClock storyClock(Ref ref) {
  final clock = StoryClock();
  ref.onDispose(clock.dispose);
  return clock;
}

/// Draws the world as [clock] tells it, and goes smoothly from any scene into
/// any other. It draws past its own edge, so clip it.
class StoryWorldPainter extends CustomPainter {
  StoryWorldPainter({required LottieComposition file, required this.clock})
    : _parts = LottieParts(file),
      super(repaint: clock);

  /// The width of the drawing compared to its height.
  static const aspectRatio = 960 / 640;

  static const _edge = 1.5;

  /// The most the time in a scene moves on without a choice that cut it short.
  static const _leap = Duration(milliseconds: 200);

  final StoryClock clock;
  final LottieParts _parts;

  ({StoryScene scene, Duration time})? _drawn;
  Duration _cutAt = Duration.zero;

  @override
  void paint(Canvas canvas, Size size) {
    final now = clock.world;
    final before = _drawn;
    if (before == null) {
      _cutAt = now.time - const Duration(seconds: 1);
    } else if (before.scene != now.scene ||
        now.time < before.time ||
        now.time - before.time > _leap) {
      _parts.cut();
      _cutAt = now.time;
    }
    _drawn = now;

    double seconds(Duration time) =>
        time.inMicroseconds / Duration.microsecondsPerSecond;
    final (:part, :frame) = _placeOf(
      now.scene,
      seconds(now.time) * _parts.frameRate,
    );
    // Its own soft edge stays outside of the picture.
    canvas
      ..save()
      ..translate(-_edge, -_edge);
    _parts.draw(
      canvas,
      Size(size.width + 2 * _edge, size.height + 2 * _edge),
      part: part,
      frame: frame,
      since: seconds(now.time - _cutAt),
    );
    canvas.restore();
  }

  /// A scene does its own part once, and then goes on with its loop.
  ({String part, double frame}) _placeOf(StoryScene scene, double frame) {
    final once = _parts.has(scene.name) ? _parts.framesOf(scene.name) : 0.0;
    if (frame < once) return (part: scene.name, frame: frame);
    final on = "${scene.name} on";
    return (part: on, frame: (frame - once) % _parts.framesOf(on));
  }

  @override
  bool shouldRepaint(StoryWorldPainter old) => old != this;
}
