import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/testing.dart";

void main() {
  List<String> told(List<skir.ReportedOnServer> servers) => [
    for (final statement in reportedRow(
      "quests:arena",
      servers: servers,
    ).statements)
      "$statement",
  ];

  skir.ServerFact facts(String version) =>
      skir.ServerFact.wrapFacts(skir.DataValue.wrapStringValue(version));

  test("servers that agree need no names", () {
    expect(told([reportedOn("Lobby"), reportedOn("Survival")]), isEmpty);
    expect(
      told([
        reportedOn("Lobby", detail: "overworld"),
        reportedOn("Survival", detail: "overworld"),
      ]),
      ["overworld"],
    );
  });

  test("servers that differ are told apart, also without a text for their "
      "facts", () {
    expect(
      told([
        reportedOn("Lobby", detail: "to 255"),
        reportedOn("Survival", detail: "to 319"),
        reportedOn("Creative", detail: "to 255"),
      ]),
      ["Lobby, Creative: to 255", "Survival: to 319"],
    );
    expect(
      told([
        reportedOn("Lobby", says: facts("one")),
        reportedOn("Survival", says: facts("two")),
      ]),
      [
        "Lobby: has its own version of it",
        "Survival: has its own version of it",
      ],
    );
  });

  test("an offline server is named with what it last said", () {
    expect(
      told([reportedOn("Lobby"), reportedOn("Survival", connected: false)]),
      ["Lobby, Survival (offline): has it"],
    );
  });

  test("a server that cannot tell is not one that never reported", () {
    expect(
      told([
        reportedOn("Lobby"),
        reportedOn("Survival", says: skir.ServerFact.cannotTell),
      ]),
      ["Lobby: has it", "Survival: cannot tell"],
    );
  });

  test("a server without the value or without a report says so", () {
    expect(
      told([
        reportedOn("Lobby"),
        reportedOn("Survival", says: skir.ServerFact.missing),
        reportedOn("Creative", says: skir.ServerFact.unreported),
        reportedOn(
          "Events",
          connected: false,
          says: skir.ServerFact.unreportedOffline,
        ),
      ]),
      [
        "Lobby: has it",
        "Survival: does not have it",
        "Creative: no report yet",
        "Events (offline): never reported",
      ],
    );
  });
}
