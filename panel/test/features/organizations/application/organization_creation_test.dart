import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  Future<World> worldWhere({required bool allowed, bool waited = false}) async {
    final world = testWorld([
      signedIn(ada),
      userBackend(),
      organizationCreation(allowed: allowed),
    ]);
    if (waited) {
      world.deviceStorage.setItem(CreationUnlocked.storageKey(ada.id), "true");
    }
    await world.initialized();
    world.watch(creationUnlockedProvider);
    await world.container.read(userIdProvider.future);
    return world;
  }

  test("whoever never waited hears nothing about creating", () async {
    final world = await worldWhere(allowed: true);

    expect(world.container.read(creationUnlockedProvider), isFalse);
  });

  test("whoever waited hears it once, also on a later visit", () async {
    final world = await worldWhere(allowed: true, waited: true);
    expect(world.container.read(creationUnlockedProvider), isTrue);

    world.container.read(creationUnlockedProvider.notifier).told();

    expect(world.container.read(creationUnlockedProvider), isFalse);
    world.container.invalidate(creationUnlockedProvider);
    expect(world.container.read(creationUnlockedProvider), isFalse);
  });

  test("it is heard at once when it happens while the panel is open", () async {
    final world = await worldWhere(allowed: false);
    expect(world.container.read(creationUnlockedProvider), isFalse);

    world.container.read(creationAccessProvider.notifier).allow();

    expect(world.container.read(creationUnlockedProvider), isTrue);
  });
}
