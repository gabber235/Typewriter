import "package:flutter_test/flutter_test.dart";
import "package:typewriter_testkit/testing.dart";

import "../../integration_test/support/scenario_selection.dart";

/// A registered scenario proving [requirement].
RegisteredScenario proving(String requirement) =>
    RegisteredScenario(requirement, "holds");

/// The ids of the scenarios of [registered] that [selection] runs, in the order
/// it runs them.
List<String> runs(
  ScenarioSelection selection,
  List<RegisteredScenario> registered,
) {
  final selected = selection.selects(registered);
  return [
    for (final position in selection.order(registered))
      if (selected[position]) registered[position].id,
  ];
}

/// The seconds the scenarios [selection] runs take, out of [seconds], one
/// scenario per requirement registered in the order of [seconds].
int secondsOf(
  ScenarioSelection Function(Map<String, int> measured) selection,
  Map<String, int> seconds,
) {
  final measured = {
    for (final MapEntry(key: requirement, value: time) in seconds.entries)
      proving(requirement).id: time,
  };
  return runs(selection(measured), [
    for (final requirement in seconds.keys) proving(requirement),
  ]).fold(0, (total, id) => total + measured[id]!);
}

void main() {
  test("every scenario of a split runs in exactly one of its shards, "
      "whatever its times know", () {
    for (var seed = 0; seed < 200; seed++) {
      final generator = Generator(seed);
      final count = generator.integer(30);
      final registered = [
        for (var index = 0; index < count; index++)
          proving("${generator.word().toUpperCase()}-$index"),
      ];
      final stale = generator.integer(4);
      final seconds = {
        // Some scenarios are measured, some new, and some times name a
        // scenario that was renamed or removed since.
        for (final scenario in registered)
          if (generator.chance(0.6)) scenario.id: generator.integer(200),
        for (var gone = 0; gone < stale; gone++)
          "[GONE-$gone] held": generator.integer(200),
      };
      final shards = generator.integer(6, min: 1);
      final split = [
        for (var shard = 1; shard <= shards; shard++)
          ScenarioSelection(
            shard: shard,
            shards: shards,
            seconds: seconds,
          ).selects(registered),
      ];
      for (var position = 0; position < registered.length; position++) {
        expect(
          split.where((selected) => selected[position]),
          hasLength(1),
          reason: "seed $seed, position $position of $shards shards",
        );
      }
    }
  });

  test("a suite timed like the panel web suite splits into two shards that "
      "finish together", () {
    // One run's scenario times on a CI runner, in the order they register.
    const seconds = {
      "AUTH-1": 12,
      "REALM-1": 8,
      "REALM-1.E1": 22,
      "ORG-1": 8,
      "JOIN-1": 23,
      "JOIN-1.E1": 26,
      "JOIN-1.E2": 17,
      "MEMBER-1": 24,
      "BOOK-1": 16,
      "BOOK-3": 23,
      "PAGE-1": 26,
      "LINK-1": 26,
      "SEARCH-1": 15,
      "GUARD-1": 13,
      "CONFLICT-1": 29,
      "PUB-1": 17,
      "PUB-1.E1": 20,
      "CONN-1": 18,
      "CONN-1.E1": 112,
    };
    final first = secondsOf(
      (measured) => ScenarioSelection(shard: 1, shards: 2, seconds: measured),
      seconds,
    );
    final second = secondsOf(
      (measured) => ScenarioSelection(shard: 2, shards: 2, seconds: measured),
      seconds,
    );

    expect((first - second).abs(), lessThanOrEqualTo(8));
  });

  test("a scenario longer than the rest of the suite runs alone", () {
    final registered = [
      for (final requirement in ["AUTH-1", "CONN-1.E1", "ORG-1", "REALM-1"])
        proving(requirement),
    ];
    final seconds = {
      "[AUTH-1] holds": 10,
      "[CONN-1.E1] holds": 100,
      "[ORG-1] holds": 10,
      "[REALM-1] holds": 10,
    };
    final slowest = [
      for (var shard = 1; shard <= 2; shard++)
        runs(
          ScenarioSelection(shard: shard, shards: 2, seconds: seconds),
          registered,
        ),
    ].firstWhere((shard) => shard.contains("[CONN-1.E1] holds"));

    expect(slowest, ["[CONN-1.E1] holds"]);
  });

  test("scenarios the times do not know yet spread over the shards", () {
    final registered = [
      for (final requirement in [
        "AUTH-1",
        "ORG-1",
        "REALM-1",
        "BOOK-1",
        "NEW-1",
        "NEW-2",
        "NEW-3",
        "NEW-4",
      ])
        proving(requirement),
    ];
    final seconds = {
      for (final requirement in ["AUTH-1", "ORG-1", "REALM-1", "BOOK-1"])
        "[$requirement] holds": 20,
    };
    for (var shard = 1; shard <= 2; shard++) {
      final fresh = runs(
        ScenarioSelection(shard: shard, shards: 2, seconds: seconds),
        registered,
      ).where((id) => id.startsWith("[NEW-"));
      expect(fresh, hasLength(2), reason: "shard $shard");
    }
  });

  test("a rerun of failed scenarios stays inside its shard", () {
    final registered = [
      for (final requirement in ["AUTH-1", "REALM-1", "ORG-1", "CONN-1.E1"])
        proving(requirement),
    ];
    const seconds = {
      "[AUTH-1] holds": 12,
      "[REALM-1] holds": 8,
      "[ORG-1] holds": 8,
      "[CONN-1.E1] holds": 112,
    };
    final first = ScenarioSelection(shard: 2, shards: 2, seconds: seconds);
    final rerun = ScenarioSelection(
      ids: const ["[AUTH-1] holds", "[CONN-1.E1] holds"],
      shard: 2,
      shards: 2,
      seconds: seconds,
    );

    expect(runs(first, registered), [
      "[AUTH-1] holds",
      "[REALM-1] holds",
      "[ORG-1] holds",
    ]);
    expect(runs(rerun, registered), ["[AUTH-1] holds"]);
  });

  test("a selection names a scenario by its id or its requirement", () {
    final selection = ScenarioSelection(
      ids: const ["CONN-1", "[AUTH-1] signs out"],
    );

    expect(
      runs(selection, const [
        RegisteredScenario("CONN-1", "reconnects"),
        RegisteredScenario("AUTH-1", "signs out"),
        RegisteredScenario("AUTH-1", "signs in"),
        RegisteredScenario("CONN-1.E1", "resumes"),
      ]),
      ["[CONN-1] reconnects", "[AUTH-1] signs out"],
    );
  });

  test("a seed repeats its order, and another seed gives another", () {
    final registered = [
      for (var index = 1; index <= 19; index++) proving("CASE-$index"),
    ];
    List<String> shuffled(int seed) =>
        runs(ScenarioSelection(seed: seed), registered);
    final inOrder = runs(ScenarioSelection(), registered);

    expect(inOrder, [for (final scenario in registered) scenario.id]);
    expect(shuffled(7), shuffled(7));
    expect(shuffled(7), isNot(shuffled(8)));
    expect(shuffled(7), isNot(inOrder));
  });

  test("a shuffled part runs the scenarios it runs unshuffled, in the order "
      "the whole suite has", () {
    for (var seed = 0; seed < 200; seed++) {
      final generator = Generator(seed);
      final count = generator.integer(30);
      final registered = [
        for (var index = 0; index < count; index++) proving("CASE-$index"),
      ];
      final seconds = {
        for (final scenario in registered) scenario.id: generator.integer(200),
      };
      final ids = [
        for (final scenario in registered)
          if (generator.chance(0.5)) scenario.id,
      ];
      final shards = generator.integer(4, min: 1);
      final whole = runs(ScenarioSelection(seed: seed), registered);
      for (var shard = 1; shard <= shards; shard++) {
        ScenarioSelection part({int? seed}) => ScenarioSelection(
          ids: ids,
          shard: shard,
          shards: shards,
          seconds: seconds,
          seed: seed,
        );
        final plain = runs(part(), registered);
        final shuffled = runs(part(seed: seed), registered);
        final reason = "seed $seed, shard $shard of $shards";
        expect(shuffled, unorderedEquals(plain), reason: reason);
        expect(shuffled, [
          for (final id in whole)
            if (plain.contains(id)) id,
        ], reason: reason);
      }
    }
  });
}
