import "package:typewriter_panel/typewriter_panel.dart";

/// The colors of the story's world and of what is said in it. They are the same
/// in both themes, for the mine is as dark in both.
abstract final class StoryColors {
  // What is said in the world.
  static const bubble = Color(0xFFFFFBF2);
  static const bubbleInk = Color(0xFF241F3D);
  static const bubbleShadow = Color(0x40000000);
  static const glass = Color(0xE6191527);
  static const onGlass = Color(0xFFFFF7E6);
  static const flame = Color(0xFFFFC45E);

  /// What is not written yet, but has its place.
  static const unseen = Color(0x00000000);

  // Pip, as small as an icon.
  static const pip = Color(0xFF86BF6F);
  static const pipEyes = Color(0xFFFFFFFF);
  static const pipDark = Color(0xFF1D1830);
  static const pipLock = Color(0xFFEE8B3A);

  // The lamps.
  static const lantern = Color(0xFFFF9E45);
  static const gate = Color(0xFF29F2D1);
  static const emerald = Color(0xFF33FF80);

  // What shines and what does not.
  static const darkness = Color(0xFF0E0B18);
  static const bar = Color(0xFF050409);
  static const shadow = Color(0xFF1B1030);
  static const feather = Color(0xFFE9E2F5);
  static const gateGlow = Color(0xFF46FFE0);
  static const lanternGlow = Color(0xFFFF9A3C);
  static const headlampGlow = Color(0xFFFFE2A0);
  static const emeraldGlow = Color(0xFF3DFFA0);
  static const shaft = Color(0xFF3FF2D0);
  static const warmMote = Color(0xFFFFC27A);
  static const coldMote = Color(0xFF7DFFE6);
}
