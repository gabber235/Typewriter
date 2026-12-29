part of "../story.dart";

/// How cloth, hair and skin fall in the pack. Everybody wears their own colors
/// on these.
class _Wardrobe {
  _Wardrobe(_Pictures pictures)
    : _man = pictures["steve"],
      _woman = pictures["alex"],
      _shirt = pictures["mobs_mc_zombie"];

  final _Picture _man;
  final _Picture _woman;
  final _Picture _shirt;

  /// Under the chin, the only skin of a whole side of a head. It is much darker
  /// at its edge, which would look like dirt on a face.
  _Paint face(int color) => _man.part(16, 0, 8, 8).toned(color, depth: 0.35);
  _Paint hand(int color) => _man.part(44, 30, 4, 2).toned(color, depth: 0.6);

  _Paint hair(int color, {bool top = false}) =>
      _woman.part(top ? 8 : 24, top ? 0 : 8, 8, 8).toned(color, depth: 1.2);
  _Paint chest(int color) => _shirt.part(20, 20, 8, 7).toned(color);
  _Paint back(int color) => _shirt.part(32, 20, 8, 7).toned(color);
  _Paint flank(int color) => _shirt.part(16, 20, 4, 7).toned(color);
  _Paint shoulders(int color) => _man.part(44, 16, 4, 4).toned(color);
  _Paint sleeve(int color, {bool side = false}) =>
      _man.part(side ? 40 : 44, 20, 4, 7).toned(color);
  _Paint trousers(int color, {bool side = false}) =>
      _man.part(side ? 0 : 4, 20, 4, 9).toned(color);
  _Paint shoe(int color, {bool side = false}) =>
      _man.part(side ? 0 : 4, 30, 4, 2).toned(color);
}

/// Everybody who is alive. Each has a head, a body, arms and legs under their
/// own name.
void _paintPeople(_PixelSheet sheet) {
  final wears = _Wardrobe(sheet.pictures);
  void person(
    String name, {
    required int skin,
    required int hair,
    required int shirt,
    required int trousers,
    required int shoes,
    // How far down the arm a sleeve comes and the leg the trousers, and the
    // color of a belt.
    ({int sleeve, int ankle, int? belt}) cut = (
      sleeve: 8,
      ankle: 9,
      belt: null,
    ),
    // Where there is hair on the front and on the side of the head.
    bool Function(int x, int y)? front,
    bool Function(int x, int y)? side,
    // What is special about the front and the back, when it is.
    int? Function(int x, int y)? chest,
    int? Function(int x, int y)? back,
    int? Function(int x, int y)? face,
  }) {
    final (:sleeve, :ankle, :belt) = cut;
    final skinned = wears.face(skin);
    final hairy = wears.hair(hair);
    final hand = wears.hand(skin);
    final onFront = front ?? (x, y) => y < 2 || (y == 2 && (x < 1 || x > 6));
    final onSide = side ?? (x, y) => y < 2 || (x < 4 && y < 6);

    /// A side of the body: a shirt, a belt and the top of the trousers. What is
    /// [special] has the folds of the shirt as well.
    _Paint body(
      _Paint Function(int color) shirted, [
      int? Function(int x, int y)? special,
    ]) => (x, y) {
      if (y == 10 && belt != null) return belt;
      final color = special?.call(x, y) ?? (y > 9 ? trousers : shirt);
      return shirted(color)(x, y);
    };
    sheet
      ..paint("$name front", 8, 8, (x, y) {
        if (face?.call(x, y) case final special?) {
          return wears.hair(special)(x, y);
        }
        if (onFront(x, y)) return hairy(x, y);
        // A nose, which is no more than its shade.
        final nose = y == 5 && (x == 3 || x == 4);
        return _shade(skinned(x, y), nose ? 0.86 : 1);
      })
      ..paint(
        "$name side",
        8,
        8,
        (x, y) => (onSide(x, y) ? hairy : skinned)(x, y),
      )
      ..paint("$name back", 8, 8, (x, y) => (y < 7 ? hairy : skinned)(x, y))
      ..paint("$name top", 8, 8, wears.hair(hair, top: true))
      ..paint("$name bottom", 8, 8, skinned)
      ..paint("$name body front", 8, 12, (x, y) {
        if (y == 0 && (x == 3 || x == 4)) return skinned(x, y);
        return body(wears.chest, chest)(x, y);
      })
      ..paint("$name body back", 8, 12, body(wears.back, back))
      ..paint("$name body side", 4, 12, body(wears.flank))
      ..paint("$name body top", 8, 4, wears.shoulders(shirt));
    for (final (suffix, side) in const [("", false), (" side", true)]) {
      final arm = wears.sleeve(shirt, side: side);
      final leg = wears.trousers(trousers, side: side);
      final shoe = wears.shoe(shoes, side: side);
      sheet
        ..paint(
          "$name arm$suffix",
          4,
          12,
          // A sleeve ends in a hem.
          (x, y) => y < sleeve
              ? _shade(arm(x, y), y == sleeve - 1 ? 0.8 : 1)
              : hand(x, y),
        )
        ..paint(
          "$name leg$suffix",
          4,
          12,
          (x, y) => (y < ankle ? leg : shoe)(x, y),
        );
    }
  }

  // The player: a miner in an orange shirt with braces, and a yellow helmet.
  person(
    "player",
    skin: 0xD9A07A,
    hair: 0x5B3724,
    shirt: 0xD9622B,
    trousers: 0x4A5C98,
    shoes: 0x5A4030,
    cut: (sleeve: 7, ankle: 8, belt: 0x3A2718),
    front: (x, y) => y < 2 || (y == 2 && (x < 2 || x > 5)),
    // The side goes from the back to the front.
    side: (x, y) => y < 3 || (x < 4 && y < 6) || (x == 4 && y < 5),
    chest: (x, y) {
      if (y > 9 || x != 1 && x != 6) return null;
      return y == 6 ? 0xE8C04A : 0x4A5C98;
    },
    back: (x, y) => y < 10 && (x == 2 || x == 5) ? 0x4A5C98 : null,
  );
  final helmet = sheet.pictures["gold_layer_1"].part(8, 0, 8, 8);
  final yellow = helmet.toned(0xEDBB35, depth: 0.7);
  sheet
    ..paint(
      "helmet",
      10,
      10,
      (x, y) => y == 3 ? _shade(yellow(x, y), 0.72) : yellow(x, y),
    )
    ..paint(
      "helmet top",
      10,
      10,
      (x, y) => _shade(yellow(x, y), x == 4 || x == 5 ? 1.12 : 1),
    );

  // The two who fish.
  person(
    "angler",
    skin: 0xE0AC85,
    hair: 0x7A4526,
    shirt: 0xE6E0D0,
    trousers: 0x4569A0,
    shoes: 0x6B4B30,
    chest: (x, y) {
      if (y > 9) return null;
      if (x == 1 || x == 6) return 0x4569A0;
      return y > 5 && x > 1 && x < 6 ? 0x4E74AE : null;
    },
    back: (x, y) => y < 10 && (x == 1 || x == 6) ? 0x4569A0 : null,
  );
  person(
    "rival",
    skin: 0xB67A52,
    hair: 0xC9C5BC,
    shirt: 0xA23B34,
    trousers: 0x6A5844,
    shoes: 0x4B3D2D,
    front: (x, y) => y < 1 || (y == 1 && (x < 2 || x > 5)),
    // A beard all around the mouth.
    face: (x, y) => y > 4 && !(y == 6 && x > 1 && x < 6) ? 0xC9C5BC : null,
    side: (x, y) => y < 1 || (x < 3 && y < 5) || (y > 4 && x > 4),
    chest: (x, y) => y < 10 && (x % 3 == 1 || y % 4 == 2) ? 0x7E2B27 : null,
    back: (x, y) => y < 10 && (x % 3 == 1 || y % 4 == 2) ? 0x7E2B27 : null,
  );
  final rubber = sheet.pictures["leather_layer_1"].part(24, 8, 8, 6);
  final boot = rubber.toned(0xCBA834);
  sheet.paint("boot", 16, 16, (x, y) {
    if (y == 0) return 0xE6C64A;
    return y == 5 ? 0x5F6B30 : boot(x, y);
  });

  // Ann, who is not afraid, and the one in armor.
  person(
    "ann",
    skin: 0xC98F66,
    hair: 0x40302B,
    shirt: 0xE2C072,
    trousers: 0x8A6A44,
    shoes: 0x6A4C30,
    cut: (sleeve: 3, ankle: 9, belt: null),
    front: (x, y) => y < 2 || (x == 0 && y < 7) || (x == 7 && y < 7),
    side: (x, y) => y < 2 || x < 6,
    chest: (x, y) => y == 7 ? 0x7A4A2C : null,
    back: (x, y) => y == 7 ? 0x7A4A2C : null,
  );
  const plate = 0x5ADFD8;
  person(
    "bo",
    skin: 0xEFC6A2,
    hair: 0x46D0CB,
    shirt: plate,
    trousers: 0x4BCBC6,
    shoes: 0x37AFAE,
    front: (x, y) => y < 3 || x == 0 || x == 7,
    side: (x, y) => true,
    chest: (x, y) {
      if (y == 0) return 0xB6FFF8;
      if (y == 9) return 0x1F8486;
      if (x == 3 && y < 7) return 0x9BF7F0;
      return x == 4 && y < 7 ? 0x37AFAE : null;
    },
  );
  final armor = helmet.toned(plate, depth: 0.8);
  sheet.paint("plate", 16, 16, (x, y) => y == 0 ? 0xB6FFF8 : armor(x, y));

  // The two at the camp, one of them in pyjamas.
  person(
    "toby",
    skin: 0xEDBE97,
    hair: 0xD9B25A,
    shirt: 0x8FB4DC,
    trousers: 0x8FB4DC,
    shoes: 0xEDBE97,
    chest: (x, y) => y < 10 && x == 4 && y.isOdd ? 0xF4F6FA : null,
  );
  person(
    "nora",
    skin: 0x8A5A3C,
    hair: 0x3A2B28,
    shirt: 0x4F9A63,
    trousers: 0x4C5270,
    shoes: 0xD9D6CE,
    front: (x, y) => y < 3 || (y == 3 && (x == 0 || x == 7)),
    side: (x, y) => y < 3 || (x < 5 && y < 7),
    chest: (x, y) => y > 5 && y < 9 && x > 1 && x < 6 ? 0x41834F : null,
  );
}
