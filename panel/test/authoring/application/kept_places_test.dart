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

  final pinned = keptPlacesProvider(scope, PlaceShelf.pinned);
  final tabs = keptPlacesProvider(scope, PlaceShelf.tabs);

  test("places keep their number, also in the next session", () async {
    final storage = FakeLocalStorage();
    (await session(storage)).read(pinned.notifier)
      ..keep(arrival)
      ..keep(quest)
      ..keep(harbour)
      ..takeOut(1);

    expect((await session(storage)).read(pinned), [arrival, null, harbour]);
    expect((await session(storage, user: "else")).read(pinned), isEmpty);
    expect((await session(storage)).read(tabs), isEmpty);
  });

  test("the next place fills the first number that is free", () async {
    final places = (await session(FakeLocalStorage())).read(pinned.notifier)
      ..keep(arrival)
      ..keep(quest)
      ..takeOut(0);

    expect(places.keep(wallet), 0);
    expect(places.keep(wallet), 0, reason: "It is there already.");
    expect(places.keep(harbour), 2);
  });

  test("a place put on another trades with it", () async {
    final container = await session(FakeLocalStorage());
    final places = container.read(pinned.notifier)
      ..keep(arrival)
      ..keep(quest)
      ..keep(harbour, at: 0);
    expect(container.read(pinned), [harbour, quest, arrival]);

    places.keep(harbour, at: 1);
    expect(container.read(pinned), [quest, harbour, arrival]);
  });

  test("a full row has no room for another place", () async {
    final container = await session(FakeLocalStorage());
    final places = container.read(pinned.notifier);
    for (var index = 0; index < KeptPlaces.most; index++) {
      places.keep(place("page $index"));
    }

    expect(places.keep(wallet), isNull);
    expect(places.keep(wallet, at: 3), 3);
    expect(container.read(pinned)[3], wallet);
  });

  test("tabs stand together, and what was open longest ago goes", () async {
    final container = await session(FakeLocalStorage());
    final places = container.read(tabs.notifier);
    for (var index = 0; index < KeptPlaces.most; index++) {
      places.keep(place("page $index"));
    }
    places
      ..takeOut(1)
      ..keep(wallet);
    expect(container.read(tabs), hasLength(KeptPlaces.most));
    expect(container.read(tabs), isNot(contains(null)));

    final recent = container.read(recentPlacesProvider(scope).notifier);
    for (var index = 0; index < KeptPlaces.most; index++) {
      if (index != 4) {
        recent.opened(skir.ResourceId(value: "page $index"), DateTime(2026));
      }
    }
    recent.opened(wallet.place.open, DateTime(2026));
    places.keep(arrival);
    expect(container.read(tabs), contains(arrival));
    expect(container.read(tabs), isNot(contains(place("page 4"))));
  });

  test("what cannot be read is as if it was never kept", () async {
    for (final broken in ["{", '{"open": 1}', '[{"open": 3}, "x"]']) {
      final next = await session(
        FakeLocalStorage({
          KeptPlaces.storageKey("someone", scope, PlaceShelf.pinned): broken,
        }),
      );
      expect(next.read(pinned), isEmpty, reason: broken);
    }
  });
}
