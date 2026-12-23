/// Which registered scenarios one `flutter drive` runs.
library;

import "dart:convert";
import "dart:math";

import "reported_run.dart";

/// A scenario as the suite registers it: the requirement it proves and its
/// title.
final class RegisteredScenario {
  const RegisteredScenario(this.requirement, this.title);

  final String requirement;
  final String title;

  /// Its case id, which `--only` and the measured times name it by.
  String get id => ReportedRun.id(requirement, title);
}

/// The scenarios one drive runs, those in its shard that its ids name, and
/// their order.
///
/// `cargo xtask e2e` splits a suite over several runners with `--shard`; each
/// scenario belongs to exactly one shard of a split, so the shards together run
/// the whole suite. Which one follows from the registered scenarios and their
/// measured [seconds] alone, so every shard of a run, given the same commit,
/// computes the same split. The ids never move a scenario to another shard, so
/// a rerun of failed scenarios stays inside its shard.
///
/// The scenarios run in the order they register, or in the order a [seed]
/// decides. A seed orders the whole suite and changes no selection, so a shard
/// and a rerun keep the order the whole suite has under the same seed.
class ScenarioSelection {
  ScenarioSelection({
    this.ids = const [],
    this.shard = 1,
    this.shards = 1,
    this.seconds = const {},
    this.seed,
  });

  /// The selection `cargo xtask e2e` passes: the `SCENARIOS` define, a JSON
  /// list of scenario or requirement ids, the `SHARD` of `SHARDS`, the
  /// `SCENARIO_SECONDS` define, a JSON object of measured seconds by scenario
  /// id (`panel/integration_test/scenario_times.toml`), and the `SHUFFLE` seed.
  factory ScenarioSelection.fromEnvironment() {
    const ids = String.fromEnvironment("SCENARIOS");
    const seconds = String.fromEnvironment("SCENARIO_SECONDS");
    return ScenarioSelection(
      ids: ids.isEmpty ? const [] : (jsonDecode(ids) as List).cast<String>(),
      shard: const int.fromEnvironment("SHARD", defaultValue: 1),
      shards: const int.fromEnvironment("SHARDS", defaultValue: 1),
      seconds: seconds.isEmpty
          ? const {}
          : (jsonDecode(seconds) as Map).cast<String, int>(),
      seed: const bool.hasEnvironment("SHUFFLE")
          ? const int.fromEnvironment("SHUFFLE")
          : null,
    );
  }

  /// Scenario or requirement ids; empty selects every scenario of the shard.
  final List<String> ids;

  /// The part of the split this drive runs, counted from 1.
  final int shard;

  /// The parts the suite is split into.
  final int shards;

  /// The seconds each scenario took when last measured, by scenario id. A
  /// scenario it does not name weighs as the median measured one, and a time
  /// of a scenario no longer registered weighs nothing, so stale times only
  /// make the shards less even.
  final Map<String, int> seconds;

  /// What orders the scenarios, or null for the order they register in.
  final int? seed;

  /// For each scenario of [registered], every scenario of the suite in the
  /// order they register, whether this drive runs it.
  List<bool> selects(List<RegisteredScenario> registered) {
    final shardOf = _split(registered);
    return [
      for (final (position, scenario) in registered.indexed)
        shardOf[position] == shard &&
            (ids.isEmpty ||
                ids.contains(scenario.id) ||
                ids.contains(scenario.requirement)),
    ];
  }

  /// The positions of [registered], every scenario of the suite in the order
  /// they register, in the order they run.
  List<int> order(List<RegisteredScenario> registered) {
    final positions = [for (var i = 0; i < registered.length; i++) i];
    if (seed case final seed?) positions.shuffle(Random(seed));
    return positions;
  }

  /// The shard of each scenario of [registered], counted from 1: longest
  /// first, each onto the shard with the least time so far, ties going to the
  /// scenario with the smaller id and to the lower shard.
  List<int> _split(List<RegisteredScenario> registered) {
    final measured = [for (final scenario in registered) ?seconds[scenario.id]]
      ..sort();
    final typical = measured.isEmpty ? 1 : measured[measured.length ~/ 2];
    final weights = [
      for (final scenario in registered) seconds[scenario.id] ?? typical,
    ];
    final longestFirst = [for (var i = 0; i < registered.length; i++) i]
      ..sort((a, b) {
        final byWeight = weights[b].compareTo(weights[a]);
        if (byWeight != 0) return byWeight;
        final byId = registered[a].id.compareTo(registered[b].id);
        return byId != 0 ? byId : a.compareTo(b);
      });
    final loads = List.filled(shards, 0);
    final shardOf = List.filled(registered.length, 0);
    for (final position in longestFirst) {
      var least = 0;
      for (var index = 1; index < shards; index++) {
        if (loads[index] < loads[least]) least = index;
      }
      shardOf[position] = least + 1;
      loads[least] += weights[position];
    }
    return shardOf;
  }
}
