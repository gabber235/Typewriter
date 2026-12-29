part of "../story.dart";

/// What a face shows. It is made of a few pixels, so there is little between
/// one mood and the next, as in the game.
class Mood {
  const Mood({
    this.open = 2,
    this.brows = Brows.none,
    this.wide = 2,
    this.high = 1,
    this.tooth = false,
    this.smiles = false,
  });

  /// How many pixels the eyes are open: 0 is shut, 1 narrow, 2 normal, 3 wide.
  final int open;
  final Brows brows;

  /// How many pixels the mouth is wide and high.
  final int wide;
  final int high;
  final bool tooth;

  /// Whether the corners of the mouth go up.
  final bool smiles;

  static const calm = Mood();
  static const glad = Mood(smiles: true);
  static const laughing = Mood(wide: 4, high: 2, smiles: true);
  static const proud = Mood(brows: Brows.angry, wide: 4, smiles: true);
  static const speaking = Mood(high: 2);
  static const scared = Mood(open: 3, brows: Brows.worried, high: 2);
  static const amazed = Mood(open: 3, brows: Brows.up);
  static const fierce = Mood(brows: Brows.angry, wide: 4, high: 2, tooth: true);
  static const doubting = Mood(brows: Brows.up);
}

enum Brows { none, up, angry, worried }

/// The eyes, brows and mouth on the front of a head of eight pixels. Every part
/// is whole pixels and keeps to those of the head.
class Face {
  /// The face of who has that [name], and so an iris of their own.
  Face(
    Pixels pixels,
    String name, {
    String white = "eye white",
    String brow = "brow",
    String mouth = "mouth",
  }) {
    Box pixel(String name, [double wide = 1, double high = 1]) =>
        Box(0, 0, _front, wide, high, 0.02, pixels.all(name));
    _whites = [pixel(white, 2), pixel(white, 2)];
    _pupils = [pixel("$name iris"), pixel("$name iris")];
    _lids = [pixel(brow, 2), pixel(brow, 2)];
    _brows = [for (var i = 0; i < 4; i++) pixel(brow)];
    _mouth = pixel(mouth, 2);
    _corners = [pixel(mouth), pixel(mouth)];
    _tooth = pixel(white);
  }

  static const _front = 4.02;

  /// The row of the eyes and that of the mouth, from the chin.
  static const _eyes = 3.0;
  static const _lips = 1.0;

  late final List<Box> _whites;
  late final List<Box> _pupils;
  late final List<Box> _lids;

  /// Of each eye the pixel on the outside, and the one near the nose.
  late final List<Box> _brows;
  late final Box _mouth;
  late final List<Box> _corners;
  late final Box _tooth;

  List<Box> get boxes => [
    ..._whites,
    ..._pupils,
    ..._lids,
    ..._brows,
    _mouth,
    ..._corners,
    _tooth,
  ];

  /// Shows a [mood], and looks to a [side] and [up], each from -1 to 1.
  void show(Mood mood, {double side = 0, double up = 0, bool blinks = false}) {
    final open = blinks ? 0 : mood.open;
    for (var i = 0; i < 2; i++) {
      final out = i == 0 ? -1.0 : 1.0;
      _whites[i]
        ..shown = open > 0
        ..x = out * 2
        ..y = _eyes
        ..high = max(1, open).toDouble();
      final looks = side.abs() < 0.34 ? -out : side.sign;
      _pupils[i]
        ..shown = open > 0
        ..x = out * 2 + looks * 0.5
        ..high = min(2, open).toDouble()
        ..y = _eyes + (open > 2 && up > -0.34 ? 1 : 0);
      _lids[i]
        ..shown = open == 0
        ..x = out * 2
        ..y = _eyes;
      final rest = _eyes + max(1, open) + (mood.brows == Brows.up ? 1 : 0);
      final slants = switch (mood.brows) {
        Brows.angry => (1, 0),
        Brows.worried => (0, 1),
        _ => (0, 0),
      };
      _brows[i * 2]
        ..shown = mood.brows != Brows.none
        ..x = out * 2.5
        ..y = rest + slants.$1;
      _brows[i * 2 + 1]
        ..shown = mood.brows != Brows.none
        ..x = out * 1.5
        ..y = rest + slants.$2;
    }
    _mouth
      ..wide = mood.wide.toDouble()
      ..high = mood.high.toDouble()
      ..y = _lips + 1 - mood.high;
    for (final (i, corner) in _corners.indexed) {
      corner
        ..shown = mood.smiles
        ..x = (i == 0 ? -1 : 1) * min(3.5, mood.wide / 2 + 0.5)
        // Those of an open mouth are next to it, or it would run into the eyes.
        ..y = mood.high > 1 ? _lips : _lips + 1;
    }
    _tooth
      ..shown = mood.tooth
      ..x = mood.wide / 2 - 0.5 - (mood.wide > 2 ? 1 : 0)
      ..y = _lips;
  }
}
