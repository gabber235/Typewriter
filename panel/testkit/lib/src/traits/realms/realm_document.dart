import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/trait.dart";
import "package:typewriter_testkit/src/core/world.dart";

/// The seeded Realm cannot read its saved document once the panel opened,
/// so authoring shows the content as unavailable with [failure].
Trait realmDocumentFails(Object failure) => _RealmDocumentFails(failure);

final class _RealmDocumentFails extends Trait {
  const _RealmDocumentFails(this.failure);

  final Object failure;

  @override
  Slot get slot => const Slot("realm document");

  @override
  String get description => "realmDocumentFails($failure)";

  @override
  void applyTo(WorldBuilder world) =>
      world.onStart((started) => started.requireRealm.fail(failure));
}

/// The saved document of the Realm never arrives, so the panel keeps showing
/// that it loads.
const Trait realmDocumentLoads = _RealmDocumentLoads();

final class _RealmDocumentLoads extends Trait {
  const _RealmDocumentLoads();

  @override
  Slot get slot => const Slot("realm document");

  @override
  String get description => "realmDocumentLoads";

  @override
  void applyTo(WorldBuilder world) => world.overrides.add(
    workingAuthoringDocumentProvider.overrideWith(
      (ref, scope) => const AsyncLoading(),
    ),
  );
}
