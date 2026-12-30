import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";

/// The typewriter character shows and moves, as it does for a person.
const Trait livelyCharacter = _Character(away: false);

/// The file of the typewriter character never arrives, so its place stays
/// empty.
const Trait awayCharacter = _Character(away: true);

final class _Character extends Trait {
  const _Character({required this.away});

  final bool away;

  @override
  Slot get slot => Slot.character;

  @override
  String get description => away ? "awayCharacter" : "livelyCharacter";

  @override
  void applyTo(WorldBuilder world) {
    if (!away) return;
    world.overrides.add(
      characterFileProvider.overrideWith(
        (ref) => Completer<LottieComposition>().future,
      ),
    );
  }
}
