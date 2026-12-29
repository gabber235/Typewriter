import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "page_run.freezed.dart";
part "page_run.g.dart";

enum RunStepState { done, running, failed }

/// One entry that ran for a player.
@freezed
abstract class RunStep with _$RunStep {
  const factory RunStep({
    required skir.ResourceId entry,
    required RunStepState state,

    /// What led to it, or null for what began the run.
    skir.ResourceId? from,

    /// What it came to for this player, in words, such as the message they read.
    String? shown,

    /// What the parts of its formulas gave, by how each part is written.
    @Default(<String, String>{}) Map<String, String> gave,
  }) = _RunStep;
}

/// What the entries of a page did for the player a person follows, in order.
@freezed
abstract class PageRun with _$PageRun {
  const factory PageRun({
    required String player,
    required List<RunStep> steps,
  }) = _PageRun;

  const PageRun._();

  RunStep? of(skir.ResourceId entry) =>
      steps.lastWhereOrNull((step) => step.entry == entry);

  /// Says what the parts of the formulas in [entry] gave when it ran last.
  ///
  /// One run always answers with the same watcher, so a formula that is open
  /// asks again only when the run moves on.
  FormulaWatcher valuesOf(skir.ResourceId entry) =>
      (_watchers[this] ??= {})[entry] ??= (source, part) async =>
          of(entry)?.gave[part.textInside(source)];

  static final _watchers = Expando<Map<skir.ResourceId, FormulaWatcher>>();

  GraphTrail trail(Iterable<PortableResourceEdge> lines) => GraphTrail(
    elements: {for (final step in steps) GraphIdentifier(step.entry.value)},
    lines: {
      for (final line in lines)
        if (steps.any(
          (step) => step.from == line.source && step.entry == line.target,
        ))
          line.id,
    },
  );
}

/// The last run on [page] of the player that is followed in [scope].
///
/// The game does not tell yet which entries it runs, so there never is one.
@riverpod
PageRun? pageRun(Ref ref, AuthoringScope scope, skir.ResourceId page) => null;
