import "package:flutter_test/flutter_test.dart";

import "../../integration_test/support/scenario_selection.dart";

void main() {
  test("every scenario of a split runs in exactly one of its shards", () {
    for (var shards = 1; shards <= 5; shards++) {
      final split = [
        for (var shard = 1; shard <= shards; shard++)
          ScenarioSelection(shard: shard, shards: shards),
      ];
      for (var position = 0; position < 40; position++) {
        final running = split.where(
          (selection) => selection.selects(
            position: position,
            id: "[CONN-1] reconnects",
            requirement: "CONN-1",
          ),
        );
        expect(running, hasLength(1), reason: "position $position of $shards");
      }
    }
  });

  test("a rerun of failed scenarios stays inside its shard", () {
    final first = ScenarioSelection(shard: 1, shards: 2);
    final rerun = ScenarioSelection(
      ids: const ["[AUTH-1] signs out", "[REALM-1] opens"],
      shard: 1,
      shards: 2,
    );
    final registered = {
      "[AUTH-1] signs out": "AUTH-1",
      "[REALM-1] opens": "REALM-1",
      "[ORG-1] lists": "ORG-1",
    };

    List<String> runs(ScenarioSelection selection) => [
      for (final (position, MapEntry(key: id, value: requirement))
          in registered.entries.indexed)
        if (selection.selects(
          position: position,
          id: id,
          requirement: requirement,
        ))
          id,
    ];

    expect(runs(first), ["[AUTH-1] signs out", "[ORG-1] lists"]);
    expect(runs(rerun), ["[AUTH-1] signs out"]);
  });

  test("a selection names a scenario by its id or its requirement", () {
    final selection = ScenarioSelection(
      ids: const ["CONN-1", "[AUTH-1] signs out"],
    );
    bool selects(String id, String requirement) =>
        selection.selects(position: 0, id: id, requirement: requirement);

    expect(selects("[CONN-1] reconnects", "CONN-1"), isTrue);
    expect(selects("[AUTH-1] signs out", "AUTH-1"), isTrue);
    expect(selects("[AUTH-1] signs in", "AUTH-1"), isFalse);
    expect(selects("[CONN-1.E1] resumes", "CONN-1.E1"), isFalse);
  });
}
