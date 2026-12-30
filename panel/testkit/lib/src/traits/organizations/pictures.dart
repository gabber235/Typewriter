import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";

/// The user may use pictures of their own, which [pictures] chooses and stores.
Trait ownPicturesFrom(OwnPictures pictures) => _OwnPicturesFrom(pictures);

final class _OwnPicturesFrom extends Trait {
  const _OwnPicturesFrom(this.pictures);

  final OwnPictures pictures;

  @override
  Slot get slot => const Slot("own pictures");

  @override
  String get description => "ownPicturesFrom($pictures)";

  @override
  void applyTo(WorldBuilder world) =>
      world.overrides.add(ownPicturesProvider.overrideWithValue(pictures));
}
