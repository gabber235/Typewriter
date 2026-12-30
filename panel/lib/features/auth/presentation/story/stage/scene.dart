part of "../story.dart";

/// The world of a story: its set of blocks, who plays in it, its lamps and its
/// camera.
abstract class Scene {
  Scene(this.pixels);

  final Pixels pixels;

  /// The story it is the world of.
  Tale get tale;

  /// Keeps [whoMatters] in the picture.
  late final framing = Framing(this);

  Blocks get blocks;

  late Shot shot;
  late Light light;

  /// How far the edges are in that make a cutscene of it.
  double wideness = 0;

  /// Puts everybody and everything in its place for one moment.
  void play(Take take);

  /// Everything that moves or stands between what moves.
  List<Thing> get things;

  /// Who acts, speaks or is looked at in that moment, and what they need for
  /// it. The camera never cuts them off. Who only walks in or out does not
  /// count yet, or no longer.
  List<Thing> whoMatters(Take take) => const [];

  /// Which part of the picture a title takes from the top, so nobody who matters
  /// stands behind it. The camera makes that room a little before.
  double titled(Take take) => 0;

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
