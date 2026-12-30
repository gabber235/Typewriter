import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  test("a realm stands above the servers that play its content", () {
    final layout = _place(_organization([3]));

    final head = layout.rects["host:r0"]!;
    for (var i = 0; i < 3; i++) {
      final server = layout.rects["host:r0e$i"]!;
      expect(server.y, greaterThanOrEqualTo(head.bottom));
      expect(layout.paths["engine:r0e$i"]!.last.dx, server.x);
    }
  });

  test("what runs on a host stands inside its card", () {
    final layout = _place(_organization([1, 0]));

    final host = layout.rects["host:r0"]!;
    final realm = layout.rects["realm:r0"]!;
    expect(realm.x, greaterThanOrEqualTo(host.x));
    expect(realm.y, greaterThan(host.y));
    expect(realm.right, lessThanOrEqualTo(host.right));
    expect(realm.bottom, lessThanOrEqualTo(host.bottom));
  });

  for (final narrow in [false, true]) {
    final page = narrow ? "a phone" : "a wide page";

    test("on $page no cards overlap and no line crosses a card", () {
      for (final servers in [
        <int>[],
        [0],
        [1],
        [4, 1, 1],
        [14, 9, 7, 4, 3, 0],
      ]) {
        final organization = _organization(
          servers,
          idle: servers.length,
          other: servers.length * 2,
          crossing: servers.length > 1,
        );
        final layout = _place(organization, narrow: narrow);
        final overview = _overview(organization);
        final cards = {
          for (final group in overview.groups)
            for (final card in group.cards)
              card.id.id: layout.rects[card.id.id]!,
        };
        final all = [...cards.values, ...layout.captions.values];
        for (final (index, one) in all.indexed) {
          for (final other in all.skip(index + 1)) {
            expect(one.overlaps(other), isFalse, reason: "$one and $other");
          }
        }
        for (final MapEntry(key: engine, value: path) in layout.paths.entries) {
          for (var i = 1; i < path.length; i++) {
            final line = Rect.fromPoints(path[i - 1], path[i]).inflate(0.1);
            for (final MapEntry(key: id, value: card) in cards.entries) {
              final inside = Rect.fromLTRB(
                card.x + 0.2,
                card.y + 0.2,
                card.right - 0.2,
                card.bottom - 0.2,
              );
              expect(
                line.overlaps(inside),
                isFalse,
                reason: "the line to $engine crosses $id",
              );
            }
          }
        }
        if (narrow) {
          expect(
            cards.values.every(
              (card) => card.right <= ServicesLayout.slotWidth,
            ),
            isTrue,
          );
        }
      }
    });
  }

  test("a new server moves nothing but what stands below its group", () {
    for (final grown in [0, 1, 2, 3]) {
      final sizes = [4, 9, 1, 3];
      final before = _place(_organization(sizes, idle: 3, other: 4));
      final after = _place(
        _organization([...sizes]..[grown] += 1, idle: 3, other: 4),
        previous: before.places,
      );

      expect(
        after.places["host:r$grown"],
        before.places["host:r$grown"],
        reason: "the group that grows stays where it is",
      );
      for (final MapEntry(key: id, value: place) in before.places.entries) {
        expect(after.places[id]!.slot, place.slot, reason: id);
        expect(after.places[id]!.row, greaterThanOrEqualTo(place.row));
      }
      for (final MapEntry(key: id, value: rect) in before.rects.entries) {
        if (id.contains(":r$grown")) {
          expect(after.rects[id], rect, reason: "$id stays in its group");
        }
      }
      expect(
        after.places.entries
            .where((entry) => before.places[entry.key] != entry.value)
            .length,
        lessThanOrEqualTo(3),
      );
    }
  });

  test("a new realm moves nothing", () {
    final before = _place(_organization([4, 2], other: 3));
    final after = _place(
      _organization([4, 2, 1], other: 3),
      previous: before.places,
    );

    for (final MapEntry(key: id, value: rect) in before.rects.entries) {
      expect(after.rects[id], rect, reason: id);
    }
  });

  test("the order in which services arrive does not matter", () {
    final organization = _organization([3, 2], idle: 2, other: 3);
    final topology = organization.topology;
    final turned = _Organization(
      organization.services.reversed.toList(),
      topologySnapshot(
        hosts: topology.hosts.toList().reversed.toList(),
        realms: topology.realms.toList().reversed.toList(),
        engines: topology.engines.toList().reversed.toList(),
      ),
    );

    expect(_place(turned).rects, _place(organization).rects);
  });
}

final class _Organization {
  const _Organization(this.services, this.topology);

  final List<skir.Service> services;
  final skir.OrganizationTopologySnapshot topology;
}

ServicesOverview _overview(_Organization organization) =>
    ServicesOverview.of(organization.services, organization.topology);

ServicesLayout _place(
  _Organization organization, {
  bool narrow = false,
  Map<String, ServicesPlace> previous = const {},
}) => ServicesLayout.place(
  _overview(organization),
  narrow: narrow,
  previous: previous,
);

/// Realms with as many servers as [servers] tells, hosts that run nothing and
/// services that only connect. When [crossing], the first host also runs an
/// engine for the last realm.
_Organization _organization(
  List<int> servers, {
  int idle = 0,
  int other = 0,
  bool crossing = false,
}) {
  final realms = [
    for (final index in servers.indexed)
      realmInstance("r${index.$1}", host: "r${index.$1}"),
  ];
  final hosts = [
    for (final (realm, count) in servers.indexed) ...[
      "r$realm",
      for (var i = 0; i < count; i++) "r${realm}e$i",
    ],
    for (var i = 0; i < idle; i++) "idle$i",
  ];
  return _Organization(
    [
      for (final (age, host) in hosts.indexed)
        service(host, createdAt: DateTime.utc(2026, 1, 1, 0, age)),
      for (var i = 0; i < other; i++)
        service(
          "other$i",
          role: skir.ServiceRole.createCustom(name: "bot", version: "1"),
          createdAt: DateTime.utc(2026, 2, 1, 0, i),
        ),
    ],
    topologySnapshot(
      hosts: [for (final host in hosts) paperHost(host)],
      realms: realms,
      engines: [
        for (final (realm, count) in servers.indexed)
          for (var i = 0; i < count; i++)
            engineInstance(
              "r${realm}e$i",
              realm: realms[realm],
              host: "r${realm}e$i",
            ),
        if (crossing)
          engineInstance("crossing", realm: realms.last, host: "r0"),
      ],
    ),
  );
}
