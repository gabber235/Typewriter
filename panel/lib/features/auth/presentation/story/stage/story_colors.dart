part of "../story.dart";

/// The colors of the story's world and of what is said in it. They are the same
/// in both themes, for the mine is as dark in both.
abstract final class StoryColors {
  // Words in the world: light on a dark glass, with a hard shadow.
  static const glass = Color(0xB8101014);
  static const words = Color(0xFFFFFFFF);
  static const wordShadow = Color(0xFF26262A);
  static const quest = Color(0xFFFFE14D);
  static const title = Color(0xFFFFD23F);

  /// What is not written yet, but has its place.
  static const unseen = Color(0x00000000);

  // Buttons and notes, which are cut out of stone.
  static const stone = Color(0xFF6B6B70);
  static const stoneChosen = Color(0xFF4F8A4C);
  static const stoneLight = Color(0xFFA6A6AC);
  static const stoneLightChosen = Color(0xFF93CC82);
  static const stoneDark = Color(0xFF47474C);
  static const stoneDarkChosen = Color(0xFF2F5C31);
  static const note = Color(0xFF222226);
  static const black = Color(0xFF000000);

  // The lamps.
  static const lantern = Color(0xFFFFC98A);
  static const soul = Color(0xFF6FE8E4);
  static const emerald = Color(0xFF4DE084);

  // What shines and what does not.
  static const darkness = Color(0xFF08080A);
  static const shadow = Color(0xFF060608);
  static const lanternGlow = Color(0xFFFFA64D);
  static const soulGlow = Color(0xFF4FD8D8);
  static const emeraldGlow = Color(0xFF3DDC78);
  static const warmMote = Color(0xFFFFC27A);
  static const coldMote = Color(0xFF8FF2EC);
}
