import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  final scope = AuthoringScope(
    organizationId: skir.recordId("organization:one"),
    realmId: skir.recordId("realm_instance:one"),
  );
  final book = skir.ResourceId(value: "book");
  final page = skir.ResourceId(value: "page");
  final morning = DateTime(2026, 5, 1, 9);
  final evening = DateTime(2026, 5, 1, 20);

  /// A new session of [user] on the device that holds [storage].
  Future<ProviderContainer> session(
    FakeLocalStorage storage, {
    String user = "someone",
  }) async {
    final container = ProviderContainer.test(
      overrides: [
        deviceStorageProvider.overrideWithValue(storage),
        userIdProvider.overrideWith((ref) async => user),
      ],
    );
    await container.read(userIdProvider.future);
    return container;
  }

  test("a place opened again comes first, also in the next session", () async {
    final storage = FakeLocalStorage();
    final recent = recentPlacesProvider(scope);
    (await session(storage)).read(recent.notifier)
      ..opened(book, morning)
      ..opened(page, morning)
      ..opened(book, evening);

    expect((await session(storage)).read(recent), [
      RecentPlace(resource: book, at: evening),
      RecentPlace(resource: page, at: morning),
    ]);
    expect((await session(storage, user: "else")).read(recent), isEmpty);
  });

  test("folders stay as a person left them, also after a new name", () async {
    final storage = FakeLocalStorage();
    final folders = outlineFoldersProvider(scope, book);
    (await session(storage)).read(folders.notifier)
      ..set(["Act 1", "Act 1.Cave", "Act 10"], open: false)
      ..set(["Act 1.Cave"], open: true)
      ..renamed("Act 1", "Prologue");

    expect((await session(storage)).read(folders), {
      "Prologue": false,
      "Prologue.Cave": true,
      "Act 10": false,
    });
    expect(
      (await session(storage)).read(outlineFoldersProvider(scope, page)),
      isEmpty,
    );
  });

  test(
    "what cannot be read on this device is as if it was never kept",
    () async {
      final storage = FakeLocalStorage({
        RecentPlaces.storageKey("someone", scope): "{",
        OutlineFolders.storageKey("someone", scope, book): '["Act 1"]',
      });
      final next = await session(storage);
      expect(next.read(recentPlacesProvider(scope)), isEmpty);
      expect(next.read(outlineFoldersProvider(scope, book)), isEmpty);
    },
  );

  test("going back leaves the way forward until another turn", () {
    final container = ProviderContainer.test();
    final journey = realmJourneyProvider(scope);
    final notifier = container.read(journey.notifier);
    final tag = skir.ResourceId(value: "tag");
    void go(List<skir.ResourceId> places) => places.forEach(notifier.arrived);

    go([book, page, page, tag, page]);
    expect(container.read(journey).before, book);
    expect(container.read(journey).after, tag);

    go([book, tag]);
    expect(container.read(journey).before, book);
    expect(container.read(journey).after, isNull);
  });
}
