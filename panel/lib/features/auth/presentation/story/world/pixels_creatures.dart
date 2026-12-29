part of "../story.dart";

/// Both zombies, who share their skin.
void _paintUndead(_PixelSheet sheet) {
  final zombie = sheet.pictures["mobs_mc_zombie"];
  final wears = _Wardrobe(sheet.pictures);
  final cheek = zombie.part(0, 8, 8, 8);
  final face = zombie.part(8, 8, 8, 8);
  final flesh = zombie.part(44, 24, 4, 8);
  final fleshy = zombie.part(40, 24, 4, 8);

  /// The eyes and the mouth move in the world, so there is skin under them.
  int front(int x, int y) => y == 4 || y == 6 ? cheek.at(x, y) : face.at(x, y);
  void head(String name, {_Paint? locks, bool Function(int x, int y)? side}) {
    bool onFront(int x, int y) => y < 2 || (y < 6 && (x == 0 || x == 7));
    sheet
      ..paint(
        "$name front",
        8,
        8,
        locks == null ? front : (x, y) => (onFront(x, y) ? locks : front)(x, y),
      )
      ..paint(
        "$name side",
        8,
        8,
        (x, y) => locks != null && side!(x, y) ? locks(x, y) : cheek.at(x, y),
      )
      ..paint("$name back", 8, 8, locks ?? zombie.part(24, 8, 8, 8).at)
      ..paint("$name top", 8, 8, locks ?? zombie.part(8, 0, 8, 8).at)
      ..paint("$name bottom", 8, 8, zombie.part(16, 0, 8, 8).at);
  }

  head("pip");
  final locks = wears.hair(0x5E4170);
  head(
    "mum",
    locks: locks,
    side: (x, y) => y < 2 || x < 5 || (x == 5 && y < 5),
  );

  final cream = wears.chest(0xE4DCCB);
  final red = wears.chest(0xC24B3C);
  int stripes(int x, int y) => (y % 4 < 2 ? cream : red)(x, y);
  final shorts = wears.trousers(0x3D5A96);
  final bag = sheet.pictures["leather_layer_1"].part(24, 8, 8, 6);
  final bagged = bag.toned(0xE0A02F, depth: 0.7);
  sheet
    ..paint("stripes", 4, 6, stripes)
    ..paint("pip arm", 2, 6, (x, y) => y < 2 ? stripes(x, y) : flesh.at(x, y))
    ..paint("pip leg", 2, 6, (x, y) => y < 3 ? shorts(x, y) : flesh.at(x, y))
    ..paint("bag", 4, 4, (x, y) => y == 1 ? 0x9C6A18 : bagged(x + 2, y))
    ..paint("tuft", 2, 2, wears.hair(0xB4571F));

  const dress = 0xA84C7C;
  const apron = 0xD9D2C6;
  final dressed = wears.chest(dress);
  final aproned = wears.chest(apron);
  _Paint banded(_Paint Function(int color) cloth) {
    final band = cloth(apron);
    final rest = cloth(dress);
    return (x, y) => (y == 5 ? band : rest)(x, y);
  }

  sheet
    ..paint("mum body front", 8, 12, (x, y) {
      // Pearls, and an apron with a pocket.
      if (y == 0 && x.isOdd) return 0xF4F0E4;
      if (y < 4 || x == 0 || x == 7) return dressed(x, y);
      if (y == 4) return 0xB9B0A2;
      return y == 8 && x > 1 && x < 6 ? 0xB9B0A2 : aproned(x, y);
    })
    ..paint("mum body back", 8, 12, banded(wears.back))
    ..paint("mum body side", 4, 12, banded(wears.flank))
    ..paint("mum body top", 8, 4, wears.shoulders(dress))
    ..paint("bun", 4, 4, locks);
  for (final (suffix, side) in const [("", false), (" side", true)]) {
    final skin = side ? fleshy : flesh;
    final sleeve = wears.sleeve(dress, side: side);
    final skirt = wears.trousers(dress, side: side);
    sheet
      ..paint(
        "mum arm$suffix",
        4,
        12,
        (x, y) => y < 5 ? sleeve(x, y) : skin.at(x, y),
      )
      ..paint(
        "mum leg$suffix",
        4,
        12,
        (x, y) => y < 6 ? skirt(x, y) : skin.at(x, y),
      );
  }
}

/// Everybody who is not a person, and what faces are made of.
void _paintCreatures(_PixelSheet sheet) {
  final pictures = sheet.pictures;

  // The chicken, which is as ordinary as it can be.
  final chicken = pictures["mobs_mc_chicken"];
  sheet
    ..paint("chicken", 8, 8, chicken.part(18, 15, 6, 8).at)
    ..paint("chicken head", 4, 6, chicken.part(3, 3, 4, 6).at)
    ..paint("wing", 6, 6, chicken.part(24, 19, 6, 4).at)
    ..paint("beak", 4, 2, chicken.part(16, 2, 4, 2).at)
    ..paint("wattle", 2, 2, chicken.part(16, 6, 2, 2).at)
    ..paint("claw", 3, 5, chicken.part(36, 3, 1, 5).at)
    // What faces are made of: a single pixel of each.
    ..paint("eye white", 4, 4, (_, _) => 0xF2F2F2)
    ..paint("eye dark", 4, 4, (_, _) => 0x241C1A)
    ..paint("eye blue", 4, 4, (_, _) => 0x3A5BA8)
    ..paint("eye pale", 4, 4, (_, _) => 0xF1F3DC)
    ..paint("brow", 4, 4, (_, _) => 0x3E2517)
    ..paint("brow green", 4, 4, (_, _) => 0x2C4A26)
    ..paint("mouth", 4, 4, (_, _) => 0x5A2A22)
    ..paint("mouth green", 4, 4, (_, _) => 0x233A1F);

  // Loom, tall and thin and as dark as the night.
  const night = 0x211C2A;
  final enderman = pictures["mobs_mc_enderman"];
  final dark = enderman.part(36, 20, 8, 12).toned(night);
  final limb = enderman.part(58, 2, 2, 30).toned(night);
  sheet
    ..paint("loom", 8, 12, dark)
    ..paint("loom portrait", 8, 8, (x, y) {
      if (y == 4 && x != 0 && x != 3 && x != 4 && x != 7) {
        return x == 2 || x == 5 ? 0xFFE6FF : 0xE07BFF;
      }
      return dark(x, y);
    })
    ..paint("loom limb", 2, 30, limb)
    ..paint("loom inside", 8, 8, (_, _) => 0x6A2A9E)
    ..paint("eye violet", 4, 4, (_, _) => 0xE07BFF)
    ..paint("eye bright", 4, 4, (_, _) => 0xFFE6FF)
    ..paint("mouth violet", 4, 4, (_, _) => 0x8E4DB8)
    // A carved pumpkin, which goes over a head.
    ..paint("mask front", 16, 16, pictures["pumpkin_face_off"].at)
    ..paint("mask side", 16, 16, pictures["pumpkin_side"].at)
    ..paint("mask top", 16, 16, pictures["pumpkin_top"].at);

  // What flies at night to who does not sleep.
  final bat = pictures["bat"];
  sheet
    ..paint("dusk", 16, 16, bat.part(6, 22, 6, 12).toned(0x4E61A0))
    ..paint("dusk pale", 16, 16, bat.part(0, 22, 6, 12).toned(0x7C90C4))
    ..paint("eye green", 4, 4, (_, _) => 0x9BFF5C);
}
