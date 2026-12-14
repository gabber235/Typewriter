/// Which registered scenarios one `flutter drive` runs.
library;

import "dart:convert";

/// The scenarios one drive runs: those in its shard that its ids name.
///
/// `cargo xtask e2e` splits a suite over several runners with `--shard`; each
/// scenario belongs to exactly one shard of a split, by the order scenarios
/// register in, so the shards together run the whole suite. The ids never
/// move a scenario to another shard, so `--only` and a rerun of failed
/// scenarios stay inside their shard.
class ScenarioSelection {
  ScenarioSelection({this.ids = const [], this.shard = 1, this.shards = 1});

  /// The selection `cargo xtask e2e` passes: the `SCENARIOS` define, a JSON
  /// list of scenario or requirement ids, and the `SHARD` of `SHARDS`.
  factory ScenarioSelection.fromEnvironment() {
    const ids = String.fromEnvironment("SCENARIOS");
    return ScenarioSelection(
      ids: ids.isEmpty ? const [] : (jsonDecode(ids) as List).cast<String>(),
      shard: const int.fromEnvironment("SHARD", defaultValue: 1),
      shards: const int.fromEnvironment("SHARDS", defaultValue: 1),
    );
  }

  /// Scenario or requirement ids; empty selects every scenario of the shard.
  final List<String> ids;

  /// The part of the split this drive runs, counted from 1.
  final int shard;

  /// The parts the suite is split into.
  final int shards;

  /// Whether the scenario registered at [position], counted from 0 over every
  /// scenario of the suite, with [id] and [requirement] runs.
  ///
  /// Scenarios deal out to the shards in turn, so each group of scenarios
  /// spreads over every shard.
  bool selects({
    required int position,
    required String id,
    required String requirement,
  }) =>
      position % shards == shard - 1 &&
      (ids.isEmpty || ids.contains(id) || ids.contains(requirement));
}
