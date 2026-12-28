part of "../story.dart";

/// The world of a story: its set of blocks, who plays in it, its lamps and its
/// camera.
abstract class Scene {
  Scene(this.pixels);

  final Pixels pixels;

  Blocks get blocks;

  late Shot shot;
  late Light light;

  /// How far the edges are in that make a cutscene of it.
  double wideness = 0;

  /// Puts everybody and everything in its place for one moment.
  void play(Take take);

  /// Everything that moves or stands between what moves.
  List<Thing> get things;

  /// Draws it, from what is furthest away to what is nearest.
  void paint(Easel easel, Take take) {
    easel
      ..blocks(blocks)
      ..shadows(things)
      ..players(things);
  }

  /// What is written over the world, such as a title.
  void write(Easel easel, Take take) {}
}
