import "package:flutter_test/flutter_test.dart";
import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/typewriter_testkit.dart";

final _noon = DateTime(2026, 12, 30, 12);

/// What the types of an extension say, as Kotlin published it.
void main() {
  final content = ExampleRealm.conformance.content;
  final said = XRaySaid(content.document);

  skir.ResourceId entry(String name) =>
      content.named.firstWhere((it) => it.$1.endsWith(": $name")).$2;

  final bakery = entry("Bread at the quay");
  final stall = entry("Fruit of the season");
  final fish = entry("Fish of the day");
  final sign = entry("To the lighthouse");

  XRayPath path(
    skir.ResourceId entry, {
    String event = "sale",
    String? told,
    bool failed = false,
  }) => XRayPath(
    trigger: XRayTrigger(entry: entry, event: event),
    run: "1",
    moments: [
      XRayMoment(
        id: "1",
        entry: entry,
        at: _noon,
        event: event,
        told: told,
        failed: failed,
      ),
    ],
  );

  String? happened(
    skir.ResourceId entry, {
    String? told,
    bool failed = false,
  }) => said
      .on(
        PageXRay(
          player: "Steve",
          paths: [
            RememberedPath(
              path: path(entry, told: told, failed: failed),
            ),
          ],
        ),
      )
      .visitsOf(entry)
      .single
      .moment
      .told;

  String? state(skir.ResourceId entry, {required bool holds, String? told}) =>
      said
          .on(
            PageXRay(
              player: "Steve",
              states: {
                entry: XRayState(entry: entry, holds: holds, told: told),
              },
            ),
          )
          .states[entry]
          ?.told;

  test("a type says what happened in its own words", () {
    expect(happened(fish), "Sold something");
    expect(happened(fish, failed: true), "No sale");
  });

  test("a type changes one part and takes the others from above it", () {
    expect(happened(bakery), "4 coins for bread");
    expect(state(bakery, holds: true), "Steve is shopping");
  });

  test("a type can say nothing where a type above it does", () {
    expect(happened(stall, told: "Sold"), isNull);
  });

  test("a type that says nothing leaves it to what the game tells", () {
    expect(happened(sign, told: "Pointed the way"), "Pointed the way");
    expect(state(sign, holds: false, told: "Nobody near"), "Nobody near");
    expect(happened(sign), isNull);
  });

  test("every event has a history of its own, unless its type keeps them in "
      "one", () {
    String historyOf(skir.ResourceId entry, String event) =>
        said.kept(path(entry, event: event)).trigger.event;

    expect(historyOf(bakery, "enter"), "enter");
    expect(historyOf(bakery, "leave"), "leave");
    expect(historyOf(fish, "enter"), "visit");
    expect(historyOf(fish, "leave"), "visit");
  });
}
