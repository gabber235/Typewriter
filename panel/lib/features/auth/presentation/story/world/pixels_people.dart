part of "../story.dart";

/// Everybody who came later than the mine. Each has a head, a body, arms and
/// legs under their own name.
void _paintPeople(_PixelSheet sheet) {
  void person(
    String name, {
    required int skin,
    required int hair,
    required int shirt,
    required int trousers,
    required int shoes,
    int? sleeves,
    int seed = 0,
    // Where there is hair on the front and on the side of the head.
    bool Function(int x, int y)? front,
    bool Function(int x, int y)? side,
    // What is special about the front, when it is.
    int? Function(int x, int y)? chest,
    int? Function(int x, int y)? face,
  }) {
    final skinned = _cloth(skin, seed + 1);
    final hairy = _cloth(hair, seed + 2);
    final cloth = _cloth(shirt, seed + 3);
    final legs = _cloth(trousers, seed + 4);
    final feet = _cloth(shoes, seed + 5);
    final arms = _cloth(sleeves ?? shirt, seed + 6);
    final onFront = front ?? (x, y) => y < 2 || (y == 2 && (x < 1 || x > 6));
    final onSide = side ?? (x, y) => y < 2 || (x < 4 && y < 6);
    int body(int x, int y) => y > 9 ? legs(x, y) : cloth(x, y);
    sheet
      ..paint(
        "$name front",
        8,
        8,
        (x, y) =>
            face?.call(x, y) ?? (onFront(x, y) ? hairy(x, y) : skinned(x, y)),
      )
      ..paint(
        "$name side",
        8,
        8,
        (x, y) => (onSide(x, y) ? hairy : skinned)(x, y),
      )
      ..paint("$name back", 8, 8, (x, y) => (y < 7 ? hairy : skinned)(x, y))
      ..paint("$name top", 8, 8, hairy)
      ..paint("$name bottom", 8, 8, skinned)
      ..paint("$name body front", 8, 12, (x, y) {
        if (chest?.call(x, y) case final special?) return special;
        if (y == 0 && (x == 3 || x == 4)) return skinned(x, y);
        return body(x, y);
      })
      ..paint("$name body back", 8, 12, body)
      ..paint("$name body side", 4, 12, body)
      ..paint("$name body top", 8, 4, cloth)
      ..paint("$name arm", 4, 12, (x, y) => y < 8 ? arms(x, y) : skinned(x, y))
      ..paint("$name leg", 4, 12, (x, y) => y < 9 ? legs(x, y) : feet(x, y));
  }

  // The two who fish.
  person(
    "angler",
    skin: 0xE0AC85,
    hair: 0x7A4526,
    shirt: 0xF0EBDD,
    trousers: 0x3F5F8E,
    shoes: 0x5B4028,
    seed: 400,
    chest: (x, y) {
      if (y > 9) return null;
      if (x == 1 || x == 6) return 0x3F5F8E;
      return y > 5 && x > 1 && x < 6 ? 0x4A6CA0 : null;
    },
  );
  person(
    "rival",
    skin: 0xB67A52,
    hair: 0xC9C5BC,
    shirt: 0xA23B34,
    trousers: 0x5A4B3A,
    shoes: 0x3B3023,
    seed: 410,
    front: (x, y) => y < 1 || (y == 1 && (x < 2 || x > 5)),
    // A beard all around the mouth.
    face: (x, y) => y > 4 && !(y == 6 && x > 1 && x < 6)
        ? _shade(0xC9C5BC, _dice(x, y, 419) > 0.7 ? 0.9 : 1)
        : null,
    side: (x, y) => y < 1 || (x < 3 && y < 5) || (y > 4 && x > 4),
    chest: (x, y) => y < 10 && (x % 3 == 1 || y % 4 == 2) ? 0x7E2B27 : null,
  );
  sheet.paint("boot", 16, 16, (x, y) {
    if (y == 0) return 0xE6C64A;
    return y == 5 ? 0x4B5A24 : _cloth(0xC9A62F, 418)(x, y);
  });
  // Ann, who is not afraid, and the one in armor.
  person(
    "ann",
    skin: 0xC98F66,
    hair: 0x2E2320,
    shirt: 0xE2C072,
    trousers: 0x8A6A44,
    shoes: 0x5C4027,
    sleeves: 0xC98F66,
    seed: 420,
    front: (x, y) => y < 2 || (x == 0 && y < 7) || (x == 7 && y < 7),
    side: (x, y) => y < 2 || x < 6,
    chest: (x, y) => y == 7 ? 0x7A4A2C : null,
  );
  const plate = 0x5ADFD8;
  person(
    "bo",
    skin: 0xEFC6A2,
    hair: 0x46D0CB,
    shirt: plate,
    trousers: 0x4BCBC6,
    shoes: 0x37AFAE,
    seed: 430,
    front: (x, y) => y < 3 || x == 0 || x == 7,
    side: (x, y) => true,
    chest: (x, y) {
      if (y == 0) return 0xB6FFF8;
      if (y == 9) return 0x1F8486;
      if (x == 3 && y < 7) return 0x9BF7F0;
      return x == 4 && y < 7 ? 0x37AFAE : null;
    },
  );
  sheet.paint("plate", 16, 16, (x, y) {
    if (y == 0) return 0xB6FFF8;
    return _shade(plate, _dice(x, y, 439) > 0.8 ? 0.9 : 1);
  });
  // The two at the camp, one of them in pyjamas.
  person(
    "toby",
    skin: 0xEDBE97,
    hair: 0xD9B25A,
    shirt: 0x8FB4DC,
    trousers: 0x8FB4DC,
    shoes: 0xEDBE97,
    seed: 440,
    chest: (x, y) => y < 10 && x == 4 && y.isOdd ? 0xF4F6FA : null,
  );
  person(
    "nora",
    skin: 0x8A5A3C,
    hair: 0x231A18,
    shirt: 0x4F9A63,
    trousers: 0x3B3F52,
    shoes: 0xD9D6CE,
    seed: 450,
    front: (x, y) => y < 3 || (y == 3 && (x == 0 || x == 7)),
    side: (x, y) => y < 3 || (x < 5 && y < 7),
    chest: (x, y) => y > 5 && y < 9 && x > 1 && x < 6 ? 0x41834F : null,
  );

  // Loom, tall and thin and as dark as the night.
  final dark = _cloth(0x1B1722, 460);
  sheet
    ..paint("loom", 8, 12, dark)
    ..paint("loom portrait", 8, 8, (x, y) {
      if (y == 4 && x != 0 && x != 3 && x != 4 && x != 7) {
        return x == 2 || x == 5 ? 0xFFE6FF : 0xE07BFF;
      }
      return dark(x, y);
    })
    ..paint("loom limb", 2, 30, dark)
    ..paint("loom inside", 8, 8, (_, _) => 0x6A2A9E)
    ..paint("eye violet", 4, 4, (_, _) => 0xE07BFF)
    ..paint("eye bright", 4, 4, (_, _) => 0xFFE6FF)
    ..paint("mouth violet", 4, 4, (_, _) => 0x8E4DB8)
    // A carved pumpkin with the head inside, two pixels wider than that.
    ..paint("mask side", 10, 10, _gourd)
    ..paint(
      "mask top",
      10,
      10,
      (x, y) => x > 3 && x < 6 && y > 3 && y < 6 ? 0x6E7A2E : _gourd(x, y),
    )
    ..paint("mask front", 10, 10, (x, y) {
      const carved = [
        "..........",
        "..........",
        ".oo....oo.",
        ".ooo..ooo.",
        "..oo..oo..",
        "..........",
        ".o......o.",
        ".oo.oo.oo.",
        "..oooooo..",
        "..........",
      ];
      if (carved[y][x] == "o") return y.isEven ? 0x2B1606 : 0x3A1E08;
      return _gourd(x, y);
    })
    // What flies at night to who does not sleep.
    ..paint("dusk", 16, 16, (x, y) {
      final spot = _dice(x, y, 470);
      if (spot > 0.93) return 0x7F93CC;
      return _shade(0x4A5C94, 0.88 + _spots(x, y, 4, 4, 471) * 0.26);
    })
    ..paint("dusk pale", 16, 16, (x, y) {
      final rib = x % 5 == 0;
      return rib ? 0x54669E : _shade(0x7C90C4, 0.94 + _dice(x, y, 472) * 0.1);
    })
    ..paint("eye green", 4, 4, (_, _) => 0x9BFF5C);
}

int _gourd(int x, int y) {
  if (x % 4 == 1) return 0xB9660F;
  return _dice(x, y, 463) > 0.7 ? 0xDB8420 : 0xE28F2B;
}
