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
  KeptPlace place(String id, {String? selected}) => KeptPlace(
    place: RealmPlace(
      open: skir.ResourceId(value: id),
      selected: [if (selected != null) skir.ResourceId(value: selected)],
    ),
    name: selected ?? id,
  );
  final arrival = place("arrival");
  final quest = place("tags", selected: "quest");
  final harbour = place("tags", selected: "harbour");
  final wallet = place("wallet");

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

  final pinned = keptPlacesProvider(scope);

  test("places keep their number, also in the next session", () async {
    final storage = FakeLocalStorage();
    (await session(storage)).read(pinned.notifier)
      ..keep(arrival, 0)
      ..keep(quest, 1)
      ..keep(harbour, 4)
      ..takeOut(1);

    expect((await session(storage)).read(pinned), [
      arrival,
      null,
      null,
      null,
      harbour,
    ]);
    expect((await session(storage, user: "else")).read(pinned), isEmpty);
  });

  test("a pinned place trades numbers, and a new one replaces", () async {
    final container = await session(FakeLocalStorage());
    final places = container.read(pinned.notifier)
      ..keep(arrival, 0)
      ..keep(quest, 2)
      ..keep(quest, 0);
    expect(container.read(pinned), [quest, null, arrival]);

    places.keep(arrival, 1);
    expect(container.read(pinned), [quest, arrival]);

    places.keep(wallet, 0);
    expect(container.read(pinned), [wallet, arrival]);
  });

  test("what cannot be read is as if it was never kept", () async {
    for (final broken in ["{", '{"open": 1}', '[{"open": 3}, "x"]']) {
      final next = await session(
        FakeLocalStorage({KeptPlaces.storageKey("someone", scope): broken}),
      );
      expect(next.read(pinned), isEmpty, reason: broken);
    }
  });
}
