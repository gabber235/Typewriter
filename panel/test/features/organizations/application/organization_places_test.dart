import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  List<OrganizationPlace> arrange(
    List<String> joined,
    List<String> asked, {
    List<OrganizationPlace>? before,
  }) => arrangeOrganizations(
    organizations: [for (final name in joined) organization(name)],
    requests: [for (final name in asked) userJoinRequest(name)],
    before: before,
  );

  List<String> read(List<OrganizationPlace> places) => [
    for (final place in places)
      [
        place.name,
        if (place is AskedPlace) "asked",
        if (place.motion != PlaceMotion.stands) place.motion.name,
      ].join(" "),
  ];

  test("organizations come before the ones that did not answer", () {
    expect(read(arrange(["acme"], ["globex"])), ["acme", "globex asked"]);
  });

  test("an accepted request becomes the organization in its place", () {
    final before = arrange(["acme"], ["globex", "initech"]);

    expect(read(arrange(["acme", "globex"], ["initech"], before: before)), [
      "acme",
      "globex",
      "initech asked",
    ]);
  });

  test("a request that goes before its organization comes keeps its place", () {
    final before = arrange(["acme"], ["globex", "initech"]);
    final between = arrange(["acme"], ["initech"], before: before);

    expect(read(between), ["acme", "globex asked leaves", "initech asked"]);
    expect(read(arrange(["acme", "globex"], ["initech"], before: between)), [
      "acme",
      "globex",
      "initech asked",
    ]);
  });

  test("a new organization comes after the others and before what waits", () {
    final before = arrange(["acme"], ["globex"]);

    expect(read(arrange(["acme", "initech"], ["globex"], before: before)), [
      "acme",
      "initech comes",
      "globex asked",
    ]);
  });

  test("a place closes once what it held was seen to go", () {
    final left = arrange(["acme"], [], before: arrange(["acme"], ["globex"]));

    expect(read(settleOrganizations(left)), ["acme"]);
  });

  test("a request that ran out has no place", () {
    final places = arrangeOrganizations(
      organizations: const <skir.Organization>[],
      requests: [userJoinRequest("acme", expiresAt: DateTime.utc(2020))],
    );

    expect(places, isEmpty);
  });
}
