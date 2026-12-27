import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/core/eventually.dart";
import "package:typewriter_testkit/src/core/world.dart";
import "package:typewriter_testkit/src/drivers/panel_driver.dart";

/// The changes of the seeded Realm, from a test without widgets.
extension RealmChangesOfWorld on World {
  /// Lets the seeded Realm's publication report [review] and returns the
  /// Realm's changes once it reviews them.
  Future<RealmChangesState> changesReviewing(skir.PublicationStatus review) {
    final realm = requireRealm;
    realm.publication.emit(review);
    return container.eventually(
      realmChangesProvider(realm.scope),
      (changes) => changes.publication.review == review,
      description: "the changes reviewing the publication",
    );
  }
}

/// The changes of the open Realm, as their button shows it.
extension RealmChangesOnPanel on PanelDriver {
  /// Lets the seeded Realm's publication report [review] and the panel run
  /// until the changes button, which collects changes for a moment, shows it.
  Future<void> reportPublication(skir.PublicationStatus review) async {
    world.requireRealm.publication.emit(review);
    await settleChanges();
  }

  /// Lets the panel run until the changes button, which collects changes for
  /// a moment, shows what changed.
  Future<void> settleChanges() async {
    await settle();
    await tester.pump(const CoalesceUpdates<Object>().duration);
    await settle();
  }

  /// Whether the changes button counts any problem, such as `1 problem`.
  bool get changesShowProblems =>
      find.textContaining(RegExp(r"^\d+ problems?$")).evaluate().isNotEmpty;
}
