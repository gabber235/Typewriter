part of "../story.dart";

/// How the light falls on a body: its front, its back, a side, an arm and a leg.
/// Cloth folds under an arm, at an elbow and at a knee.
const _folds = [
  "+......- +......- +..- ++.- +..-",
  "+......- +......- +..- +..- +..-",
  ".......- .......- ...- ...- ...-",
  "-+....-= -.+...-= -..- ...- .+.-",
  "=......- -......- =..- -.-= ++.-",
  "-......- =.....-= -..- +--- -.-=",
  "...-.... ...--... ...- +..- .--=",
  ".-....-. .-....-. .-.- ...- +..-",
  "-......- -......- -..- ...- ...-",
  "-------- -------- ---- ...- +..-",
  ".......- .......- ...- +..- ...-",
  "---=---- ---=---- ---- -=-= ====",
];

/// How hair falls on a head: its front, a side, the back and the top. The light
/// lies on it in a band.
const _locks = [
  ".+..+... .+...+.. ..+..+.- ..+...+.",
  "++.++.+. ++.+++.. +++.+++- .+...+..",
  ".-..-..- .-..-... .-..-..- .+..+...",
  "..-...-. -...-..- .-..-..- +...+..-",
  ".-...-.. .-...-.. ..-..-.- ..-+..+.",
  "-..-...- ..-.-..- ..-..-.- .-..+...",
  ".-...-.. -.-...-. .-..-..- ..+..-..",
  "--.--.-- --.-.--- -=-.-=-- .+..-..+",
];

/// Everybody who is alive. Each has a head, a body, arms and legs under their
/// own name, drawn letter by letter below.
void _paintPeople(_PixelSheet sheet) {
  /// Paints somebody. Their [head] is drawn from the front, the side, the back
  /// and above, and their [body] from the front, the back and the side, with an
  /// arm and a leg after that. The side of a head goes from its back to its
  /// front.
  ///
  /// A letter is the color it has in [colors]. The hair is h, the skin k, a nose
  /// n and cheeks c, which have no color of their own.
  void person(
    String name, {
    required int iris,
    required Map<String, int> colors,
    required List<String> head,
    required List<String> body,
  }) {
    final skin = colors["k"]!;
    final all = {
      ...colors,
      "n": _tone(skin, -1),
      "c": _blend(skin, 0xF0604E, 0.26),
    };
    bool isSkin(String letter) => "knc".contains(letter);

    void column(
      String part,
      int index,
      List<String> rows,
      List<String> shades, {
      double soft = 0.55,
    }) {
      final drawn = [for (final row in rows) row.split(" ")[index]];
      final light = [for (final row in shades) row.split(" ")[index]];
      sheet.paint("$name $part", drawn.first.length, drawn.length, (x, y) {
        final letter = drawn[y][x];
        final color = all[letter]!;
        if (!isSkin(letter)) return _tone(color, _stepOf(light[y][x]));
        // Skin has no folds. It is in the shade of what is over it.
        final covered = y > 0 && !isSkin(drawn[y - 1][x]);
        if (covered) return _tone(color, -0.9);
        return part.contains(" ") || drawn.length == 8
            ? _tone(color, y == 7 ? -0.5 : 0)
            : _tone(color, _stepOf(light[y][x]) * soft);
      });
    }

    column("front", 0, head, _locks);
    column("side", 1, head, _locks);
    column("back", 2, head, _locks);
    column("top", 3, head, _locks);
    column("body front", 0, body, _folds);
    column("body back", 1, body, _folds);
    column("body side", 2, body, _folds);
    column("arm", 3, body, _folds);
    column("leg", 4, body, _folds);
    sheet
      ..paint("$name bottom", 8, 8, (_, _) => _tone(skin, -0.8))
      ..paint(
        "$name body top",
        8,
        4,
        (x, y) => _tone(all[body.first[0]]!, y == 0 ? 0.8 : 0),
      );
    _paintIris(sheet, name, iris);
  }

  // The player: a miner in an orange shirt and blue overalls, with leather
  // gloves and a yellow helmet.
  person(
    "player",
    iris: 0x3E86E8,
    colors: const {
      "k": 0xEBB189,
      "h": 0x6A3F28,
      "s": 0xF07A30,
      "S": 0xF9A052,
      "b": 0x4168BC,
      "p": 0x33539C,
      "g": _gold,
      "L": 0x5E3A24,
      "w": 0x9A6236,
      "f": 0x69432B,
    },
    head: const [
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hhkkkhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhhkkh hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhhhkkkk hhhhhhhh hhhhhhhh",
      "kcknnkck hhhhkkkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhhkkkkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk kkkkkkkk kkkkkkkk hhhhhhhh",
    ],
    body: const [
      "sbskksbs sbssssbs ssss ssss bbbb",
      "sbssssbs sbssssbs ssss ssss bbbb",
      "sbssssbs ssbssbss ssss ssss bbbb",
      "sbssssbs sssbbsss ssss ssss bbbb",
      "sgbbbbgs sssbbsss ssss ssss bbbb",
      "sbbbbbbs ssbbbbss ssss SSSS bbbb",
      "sbppppbs sbbbbbbs sssb kkkk bbbb",
      "sbppppbs sbbbbbbs ssbb kkkk bbbb",
      "bbbbbbbb bbbbbbbb bbbb wwww LLLL",
      "LLLggLLL LLLLLLLL LLLL wwww ffff",
      "bbbbbbbb bbbbbbbb bbbb wwww ffff",
      "bbbbbbbb bbbbbbbb bbbb wwww ffff",
    ],
  );
  const yellow = 0xFFC933;
  sheet
    ..paint(
      "helmet",
      10,
      10,
      (x, y) => _tone(
        yellow,
        y == 0
            ? 1.6
            : y == 3
            ? -2
            : (x == 9 ? -0.8 : (x == 2 || x == 3 ? 0.9 : 0)),
      ),
    )
    ..paint("helmet top", 10, 10, (x, y) {
      final edge = min(min(x, y), min(9 - x, 9 - y));
      if (x == 4 || x == 5) return _tone(yellow, 1.8);
      if (x == 6) return _tone(yellow, -1.2);
      return _tone(yellow, edge == 0 ? 0.9 : 0);
    });

  // The two who fish: one in dungarees, and one with a beard like a bush.
  person(
    "angler",
    iris: 0x5A9A48,
    colors: const {
      "k": 0xF1BC93,
      "h": 0x9A5429,
      "s": 0xF4EDDC,
      "S": 0xFFFFFF,
      "b": 0x4A7CC4,
      "p": 0x6696D8,
      "g": _gold,
      "e": 0x8FB6E6,
      "f": 0x7A5232,
    },
    head: const [
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hhkhkkhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhhhkh hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhhhhkkk hhhhhhhh hhhhhhhh",
      "ccknnkcc hhhhkkkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhhkkkkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk hkkkkkkk hhkhhkhh hhhhhhhh",
    ],
    body: const [
      "sbSkkSbs sbssssbs ssss ssss bbbb",
      "sbssssbs sbssssbs ssss ssss bbbb",
      "sbssssbs ssbssbss ssss ssss bbbb",
      "sgbbbbgs ssbssbss ssss ssss bbbb",
      "sbbbbbbs sssbbsss ssss ssss bbbb",
      "sbppppbs ssbbbbss ssss SSSS bbbb",
      "sbppppbs sbbbbbbs ssbb kkkk bbbb",
      "sbbbbbbs sbbbbbbs sbbb kkkk bbbb",
      "bbbbbbbb bbbbbbbb bbbb kkkk eeee",
      "bbbbbbbb bbbbbbbb bbbb kkkk ffff",
      "bbbbbbbb bppbbppb bbbb kkkk ffff",
      "bbbbbbbb bppbbppb bbbb kkkk ffff",
    ],
  );
  person(
    "rival",
    iris: 0x6B7C92,
    colors: const {
      "k": 0xD99A6C,
      "h": 0xE6E2DA,
      "r": 0xD6433A,
      "R": 0xA92E30,
      "q": 0x7E2229,
      "b": 0x7C6647,
      "g": _gold,
      "f": 0x5C4731,
    },
    head: const [
      "hhhkkhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhhhhh hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhhhhkkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhhhkkkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhhkkkkk hhhhhhhh hhhhhhhh",
      "hhhnnhhh hhkkkhhh hhhhhhhh hhhhhhhh",
      "hhkkkkhh kkkkhhhh hhhhhhhh hhhhhhhh",
      "hhhhhhhh kkkhhhhh kkkkkkkk hhkkkkhh",
    ],
    body: const [
      "rRrkkrRr rRrrRrrR rRrr rRrr bbbb",
      "rRrrRrrR rRrrRrrR rRrr rRrr bbbb",
      "RqRRqRRq RqRRqRRq RqRR RqRR bbbb",
      "rRrrRrrR rRrrRrrR rRrr rRrr bbbb",
      "rRrrRrrR rRrrRrrR rRrr rRrr bbbb",
      "RqRRqRRq RqRRqRRq RqRR RqRR bbbb",
      "rRrrRrrR rRrrRrrR rRrr rRrr bbbb",
      "rRrrRrrR rRrrRrrR rRrr RRRR bbbb",
      "RqRRqRRq RqRRqRRq RqRR kkkk bbbb",
      "fffggfff ffffffff ffff kkkk bbbb",
      "bbbbbbbb bbbbbbbb bbbb kkkk bbbb",
      "bbbbbbbb bbbbbbbb bbbb kkkk bbbb",
    ],
  );
  sheet
    ..paint("boot", 16, 16, (x, y) {
      if (y == 0) return _tone(yellow, 2);
      if (y >= 5) return 0x6B5A36;
      final round = x == 1 ? 1.4 : (x > 4 ? -0.8 : 0);
      return _tone(yellow, round - (y == 1 ? 1 : 0));
    })
    ..paint(
      "boot top",
      6,
      9,
      (x, y) => _tone(yellow, x == 1 ? 1.4 : (x == 5 || y == 8 ? -0.6 : 0)),
    );

  // Ann, who is not afraid, with a flower on her shirt. And the one in armor.
  person(
    "ann",
    iris: 0x9A5A2C,
    colors: const {
      "k": 0xDDA077,
      "h": 0x5A3728,
      "o": 0xF2603C,
      "y": 0xFFC84A,
      "Y": 0xFFE08A,
      "w": 0xFFF6E2,
      "r": 0xE8433D,
      "L": 0x7A4A2C,
      "g": _gold,
      "t": 0x3F7F8C,
      "f": 0x8A5633,
    },
    head: const [
      "hhhhhhhh hhhhohhh hhhhhhhh hhhhhhhh",
      "hhhhhhhh hhhhohhh hhhhhhhh hhhhhhhh",
      "hhhkkkhh hhhhohhh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhohhh hhhhhhhh oooooooo",
      "hkkkkkkh hhhhhhkh hhhhhhhh hhhhhhhh",
      "hcknnkch hhhhhhkh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhhkkh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhkkkh hhhhhhhh hhhhhhhh",
    ],
    body: const [
      "ywwkkwwy yywwwwyy yyyy yyyy tttt",
      "yywwwwyy yyyyyyyy yyyy yyyy tttt",
      "yyyyyyyy yyyyyyyy yyyy yyyy tttt",
      "yyyyyrgy yyyyyyyy yyyy YYYY tttt",
      "yyyyyyry yyyyyyyy yyyy kkkk tttt",
      "yyyyyyyy yyyyyyyy yyyy kkkk tttt",
      "yyyyyyyy yyyyyyyy yyyy kkkk tttt",
      "LLLggLLL LLLLLLLL LLLL kkkk tttt",
      "YyyyyyyY YyyyyyyY YyyY kkkk ffff",
      "tttttttt tttttttt tttt kkkk ffff",
      "tttttttt tttttttt tttt kkkk ffff",
      "tttttttt tttttttt tttt kkkk ffff",
    ],
  );
  const plate = 0x4FDCD8;
  person(
    "bo",
    iris: 0x3FA0C8,
    colors: const {
      "k": 0xF6CDA8,
      "h": 0x45CFCF,
      "H": 0xA6FBF4,
      "p": plate,
      "l": 0xB4FFF6,
      "d": 0x2BA3B4,
      "D": 0x1F7288,
      "g": _gold,
    },
    head: const [
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "HHHHHHHH hhhhhhhh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hcknnkch hhhhhhhh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhhhhh hhhhhhhh hhhhhhhh",
      "kkkkkkkk kkkkkkkk kkkkkkkk hhhhhhhh",
    ],
    body: const [
      "llpkkpll llppppll llll llll pppp",
      "lpppppdp lppppppd lppd lppd lppd",
      "ppllpppd pppddppd pppd pppd lppd",
      "pplppppd pppddppd pppd dddd lppd",
      "pppppddd pppddppd ppdd pppp llpd",
      "ddpppddd ddpddpdd dddd lppd dddd",
      "pdddddpp pddddddp pddp lppd pppd",
      "ppppppdd pppppppd pppd lppd lppd",
      "pddddddp pddddddp pddp DDDD lppd",
      "DDDggDDD DDDDDDDD DDDD kkkk dddd",
      "lppddppd lppddppd lppd kkkk pppd",
      "ppddddpd ppddddpd pppd kkkk DDDD",
    ],
  );
  sheet.paint("plate", 16, 16, (x, y) {
    if (y == 0) return 0xC2FFF8;
    if (x < 2 && y < 6) return _tone(plate, 1.4);
    return _tone(plate, x > 7 ? -0.9 : (y > 4 ? -0.6 : 0));
  });

  // The two at the camp, one of them in pyjamas with small moons.
  person(
    "toby",
    iris: 0x3E8FA8,
    colors: const {
      "k": 0xF7CBA3,
      "h": 0xF2C75C,
      "s": 0x8FBFF2,
      "S": 0xF6FAFF,
      "m": 0xFFE58A,
    },
    head: const [
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hhhkhhkh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhhhkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhhhkkkk hhhhhhhh hhhhhhhh",
      "ccknnkcc hhhhkkkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhhkkkkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk kkkkkkkk khhkhhhk hhhhhhhh",
    ],
    body: const [
      "sSSkkSSs sSSSSSSs ssss ssss ssss",
      "ssSSSSss ssssssss ssss ssss ssms",
      "sssSssss ssmssmss smss smss ssss",
      "smsssmss ssssssss ssss ssss ssss",
      "sssSssss ssssssss ssss ssss msss",
      "ssssssss smsssmss ssms ssms ssss",
      "smsSssms ssssssss ssss ssss ssss",
      "ssssssss ssssssss ssss ssss ssms",
      "sssSssss ssmssmss smss SSSS ssss",
      "SSSSSSSS SSSSSSSS SSSS kkkk SSSS",
      "ssssssss ssssssss ssss kkkk kkkk",
      "ssssssss ssssssss ssss kkkk kkkk",
    ],
  );
  person(
    "nora",
    iris: 0x7A4524,
    colors: const {
      "k": 0xA96D45,
      "h": 0x40302F,
      "s": 0x43AE6E,
      "S": 0x5FC98A,
      "p": 0x348F5B,
      "w": 0xF6FAF2,
      "b": 0x4A5B96,
      "f": 0xF4F2EC,
      "r": 0xE8554A,
    },
    head: const [
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hhhkkhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhhhkh hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhhhhkkk hhhhhhhh hhhhhhhh",
      "kcknnkck hhhhhkkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhhhkkkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhkkkkkk hhhhhhhh hhhhhhhh",
    ],
    body: const [
      "SSSkkSSS SSSSSSSS SSSS ssss bbbb",
      "ssSSSSss SSSSSSSS ssss ssss bbbb",
      "sswsswss sSSSSSSs ssss ssss bbbb",
      "sswsswss ssSSSSss ssss ssss bbbb",
      "ssssswss ssssssss ssss ssss bbbb",
      "ssssssss ssssssss ssss ssss bbbb",
      "ssppppss ssssssss ssss ssss bbbb",
      "spppppps ssssssss ssss ssss bbbb",
      "spppppps ssssssss ssss pppp bbbb",
      "pppppppp pppppppp pppp kkkk rrrr",
      "bbbbbbbb bbbbbbbb bbbb kkkk ffff",
      "bbbbbbbb bbbbbbbb bbbb kkkk ffff",
    ],
  );

  // The grown up zombie, dressed for a visit: pearls, and an apron with a
  // pocket.
  person(
    "mum",
    iris: 0x3A4A2A,
    colors: const {
      "k": _flesh,
      "h": 0x8450A8,
      "s": 0xE0639C,
      "S": 0xF08CB8,
      "o": 0xFFF8EA,
      "w": 0xFBF1DE,
      "p": 0xE4D3B8,
      "f": 0x7A3F86,
    },
    head: const [
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hhhhhhhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hhhkkkhh hhhhhhhh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhhhkh hhhhhhhh hhhhhhhh",
      "hkkkkkkh hhhhhkkh hhhhhhhh hhhhhhhh",
      "kknkknkk hhhhkkkk hhhhhhhh hhhhhhhh",
      "kkkkkkkk hhkkkkkk hhhhhhhh hhhhhhhh",
      "knkkkkkk kkkkkkkk kkkkkkkk hhhhhhhh",
    ],
    body: const [
      "sokokoks ssssssss ssss ssss ssss",
      "ssokokss ssssssss ssss SSSS ssss",
      "sssoosss ssssssss ssss SSSS ssss",
      "swsssssw ssssssss ssss ssss ssss",
      "swwwwwws ssssssss ssss kkkk ssss",
      "wwwwwwww wwwwwwww wwww kkkk SSSS",
      "swwwwwws ssswwsss ssss kknk kkkk",
      "swppppws sswsswss ssss kkkk kkkk",
      "swpwwpws swssssws ssss kkkk knkk",
      "swppppws ssssssss ssss knkk ffff",
      "swwwwwws ssssssss ssss kkkk ffff",
      "SSSSSSSS SSSSSSSS SSSS kkkk ffff",
    ],
  );
  sheet.paint("bun", 4, 4, (x, y) => _tone(0x8450A8, y == 0 ? 1.2 : -0.6));
  _paintPip(sheet);
}

/// The skin of both zombies.
const _flesh = 0x7DB95C;

/// The small zombie: a head as large as that of a grown up, on half a body.
void _paintPip(_PixelSheet sheet) {
  const spots = [
    "........",
    ".--.....",
    ".-....+.",
    "........",
    "........",
    "......-.",
    "+....--.",
    "--------",
  ];
  final skin = _shaded(_flesh, spots);
  for (final (index, side) in const [
    "front",
    "side",
    "back",
    "top",
    "bottom",
  ].indexed) {
    sheet.paint("pip $side", 8, 8, (x, y) {
      if (index > 0) return skin(x + index * 3, y);
      // Round cheeks, and a nose that is no more than its shade.
      if (y == 5 && (x == 1 || x == 6)) return _blend(_flesh, 0xE8785A, 0.35);
      return _tone(skin(x, y), y == 5 && (x == 3 || x == 4) ? -0.8 : 0);
    });
  }
  _paintIris(sheet, "pip", 0x3A4A2A);
  const cream = 0xFFF4DE;
  const red = 0xE5513F;
  const shorts = 0x3F6FC2;
  int stripes(int x, int y) =>
      _tone(y % 4 < 2 ? cream : red, x == 3 ? -0.9 : 0);
  int bare(int x, int y) => _tone(_flesh, x == 0 ? 0.5 : -0.8);
  sheet
    ..paint("stripes", 4, 6, stripes)
    ..paint("pip arm", 2, 6, (x, y) => y < 2 ? stripes(x, y) : bare(x, y))
    ..paint(
      "pip leg",
      2,
      6,
      (x, y) => y < 3 ? _tone(shorts, x == 0 ? 0.6 : -0.6) : bare(x, y),
    )
    ..paint(
      "bag",
      4,
      4,
      (x, y) => _tone(0xFFB836, y == 1 ? -2.6 : (y == 0 ? 0.8 : 0)),
    )
    ..paint("tuft", 2, 2, (x, y) => _tone(0xE07A2E, x == 0 ? 0.8 : -0.6));
}
