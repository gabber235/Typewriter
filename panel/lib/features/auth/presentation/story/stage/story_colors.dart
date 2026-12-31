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
  static const ready = Color(0xFF8CF07A);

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

  /// One that burns under the open sky, where the night around it is blue.
  static const campLantern = Color(0xFFFFB56E);
  static const soul = Color(0xFF6FE8E4);
  static const emerald = Color(0xFF4DE084);

  /// The light that is everywhere: under the ground, by day, in the evening and
  /// at night.
  static const caveAir = Color(0xFF5E626B);
  static const dayAir = Color(0xFFA9B2C4);
  static const eveningAir = Color(0xFF9C8794);
  static const nightAir = Color(0xFF434E7C);
  static const sunLight = Color(0xFFFFEFCF);
  static const morningLight = Color(0xFFFFD9A0);
  static const eveningLight = Color(0xFFFFB56B);

  // The sky.
  static const dayTop = Color(0xFF4A97F0);
  static const dayLow = Color(0xFFC2E6FF);
  static const eveningTop = Color(0xFF5A6FB0);
  static const eveningLow = Color(0xFFFFB066);
  static const nightTop = Color(0xFF070B1E);
  static const nightLow = Color(0xFF1C2750);
  static const sun = Color(0xFFFFE37A);
  static const sunMiddle = Color(0xFFFFFBE0);
  static const eveningSun = Color(0xFFFFC45A);
  static const moon = Color(0xFFDDE4F2);
  static const moonShade = Color(0xFFF7FAFF);
  static const star = Color(0xFFFFFFFF);
  static const eveningCloud = Color(0xFFFFD3B8);

  // What is left where somebody just was.
  static const violet = Color(0xFFB45CE6);
  static const violetDark = Color(0xFF6B2E9E);
  static const violetLight = Color(0xFFE3A6FF);

  // Feathers below others.
  static const featherSoft = Color(0xFFF0F2F6);
  static const featherShade = Color(0xFFDFE3EC);

  // The water.
  static const foam = Color(0xFFE6F6FF);
  static const eveningWater = Color(0xFF2E78B4);
  static const eveningRose = Color(0xFFC6929E);
  static const deep = Color(0xFF0B1A2E);
  static const cord = Color(0xFF1B1B20);

  // What shines and what does not.
  static const darkness = Color(0xFF08080A);
  static const shadow = Color(0xFF060608);
  static const lanternGlow = Color(0xFFFFA64D);
  static const soulGlow = Color(0xFF4FD8D8);
  static const emeraldGlow = Color(0xFF3DDC78);
  static const warmMote = Color(0xFFFFC27A);
  static const coldMote = Color(0xFF8FF2EC);
}
