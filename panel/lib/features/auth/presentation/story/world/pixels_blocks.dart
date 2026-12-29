part of "../story.dart";

/// The light of the sky under which grass grows here.
const _grassLight = 0x86CC58;

/// Everything that stands on the grid, and what lies or grows on it.
void _paintBlocks(_PixelSheet sheet) {
  final pictures = sheet.pictures;
  void block(String name, _Paint color) => sheet.paint(name, 16, 16, color);

  for (final (name, picture) in const [
    ("dirt", "dirt"),
    ("sand", "sand"),
    ("deepslate", "mcl_deepslate"),
    ("deepslate bricks", "mcl_deepslate_bricks"),
    ("smooth deepslate", "mcl_deepslate_polished"),
    ("oak planks", "planks_oak"),
    ("spruce planks", "planks_spruce"),
    ("spruce log", "log_spruce"),
    ("spruce log top", "log_spruce_top"),
    ("birch log", "log_birch"),
    ("birch log top", "log_birch_top"),
    ("barrel", "mcl_barrels_barrel_side"),
    ("barrel top", "mcl_barrels_barrel_top"),
    ("melon", "melon_side"),
    ("melon top", "melon_top"),
    ("bookshelf", "bookshelf"),
    ("bookshelf top", "bookshelf_top"),
    ("red wool", "wool_colored_red"),
    ("white wool", "wool_colored_white"),
    ("poppy", "flower_rose"),
    ("dandelion", "flower_dandelion"),
    ("reed", "reeds"),
  ]) {
    block(name, pictures[picture].at);
  }

  final dirt = pictures["dirt"];
  final overlay = pictures["mcl_core_grass_block_side_overlay"].tinted(
    _grassLight,
    bright: 1.3,
  );
  block("grass top", pictures["grass_top"].toned(0x69A247, depth: 0.75));
  block("grass", (x, y) {
    final grass = overlay(x, y);
    return grass == _clear ? dirt.at(x, y) : grass;
  });
  block("grass bottom", dirt.at);
  block(
    "tuft of grass",
    pictures["mcl_flowers_tallgrass"].tinted(_grassLight, bright: 1.25),
  );

  // Along the wall, as rock lies in the game. In the pack it goes up and down.
  final rock = pictures["stone"];
  block("stone", (x, y) => rock.at(y, x));
  // Many small gems, each in a hollow of the rock.
  final ore = pictures["mcl_deepslate_emerald_ore"];
  bool gem(int x, int y) {
    final own = ore.at(x, y);
    return (own >> 8 & 0xFF) - (own >> 16 & 0xFF) > 24;
  }

  block("emerald ore", (x, y) {
    if (gem(x, y)) return _shade(ore.at(x, y), 1.35);
    final hollow =
        gem(x + 1, y) || gem(x + 15, y) || gem(x, y + 1) || gem(x, y + 15);
    return _shade(rock.at(y, x), hollow ? 0.62 : 1);
  });

  // Gray as in the game. In the pack it is as brown as the wood of a track.
  block("gravel", pictures["gravel"].toned(0x7B7672, depth: 0.8));

  /// Between the leaves it is dark, for there are more behind them.
  _Paint leaves(String name, int color) {
    final leaf = pictures[name].toned(color, depth: 0.9);
    return (x, y) {
      final own = leaf(x, y);
      return own == _clear ? _shade(color, (x + y).isEven ? 0.4 : 0.46) : own;
    };
  }

  block("birch leaves", leaves("leaves_birch", 0x7BA64B));
  block("spruce leaves", leaves("leaves_spruce", 0x4A7A50));

  // It shines, which light alone cannot make it do.
  final jewel = pictures["emerald_block"];
  int emerald(int x, int y) => _shade(jewel.at(x, y), 1.35);
  block("emerald block", emerald);
  final smooth = pictures["mcl_deepslate_polished"];
  final chiseled = pictures["mcl_deepslate_chiseled"];
  sheet
    ..paint("emerald blocks", 32, 32, emerald)
    // The gate: four by four blocks, with a frame around the emerald.
    ..paint("door", 64, 64, (x, y) {
      final edge = min(min(x, y), min(63 - x, 63 - y));
      if (edge < 2) return edge == 0 ? 0x242428 : 0x6E6E74;
      final inner = max((x - 31.5).abs(), (y - 31.5).abs());
      if (inner < 20) return inner > 18 ? 0x75757B : 0x2B2B2F;
      final corner = (x < 16 || x > 47) && (y < 16 || y > 47);
      return _shade((corner ? chiseled : smooth).at(x, y), 1.25);
    });

  // The pack has a bend from below to the right, and here it goes up.
  // Both are lighter than in the pack, or they are lost on the gravel.
  _Paint rail(String name) {
    final picture = pictures[name];
    return (x, y) {
      final own = picture.at(x, y);
      if (own == _clear) return _clear;
      final iron = (own >> 16 & 0xFF) - (own & 0xFF) < 16;
      return _shade(own, iron ? 2.8 : 1.5);
    };
  }

  final bend = rail("rail_normal_turned");
  block("rail bend", (x, y) => bend(x, 15 - y));
  final straight = rail("rail_normal");
  block("rail", straight);
  block("rail across", (x, y) => straight(y, x));

  final water = pictures["water_still"];
  for (var turn = 0; turn < _waters; turn++) {
    block(
      "water $turn",
      water.part(0, turn * 16, 16, 16).toned(0x4A82D8, depth: 0.6),
    );
  }
  block("water block", water.part(0, 0, 16, 16).toned(0x4A82D8, depth: 2.4));
}
