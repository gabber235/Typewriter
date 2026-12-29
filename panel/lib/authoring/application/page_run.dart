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

    /// When it began.
    required DateTime at,

    /// When it was over, or null while it goes on.
    DateTime? until,

    /// What led to it, or null for what began the run.
    skir.ResourceId? from,

    /// How long after that it began.
    Duration? after,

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

  /// How far along the run [step] began, from 0 to 1. Half of it is its turn and
  /// half its time, so one long wait does not press the rest together.
  double _along(RunStep step) {
    final turns = steps.length - 1;
    if (turns == 0) return 1;
    final turn = steps.indexOf(step) / turns;
    final all = steps.last.at.difference(steps.first.at).inMicroseconds;
    if (all <= 0) return turn;
    final passed = step.at.difference(steps.first.at).inMicroseconds;
    return (turn + clampDouble(passed / all, 0, 1)) / 2;
  }

  /// The way of the run along [lines]. What just happened is warm, and what led
  /// to it cools down.
  GraphTrail trail(Iterable<PortableResourceEdge> lines) => GraphTrail(
    elements: {
      for (final step in steps)
        GraphIdentifier(step.entry.value): GraphGlow(
          heat: 0.25 + 0.75 * _along(step),
          alive: step.state == RunStepState.running,
          broken: step.state == RunStepState.failed,
        ),
    },
    lines: {
      for (final step in steps)
        for (final line in lines)
          if (step.from == line.source && step.entry == line.target)
            line.id: _along(step),
    },
  );
}

/// The last run on [page] of the player that is followed in [scope].
///
/// The engine records which entries it runs, when and why (`ReadEvidence`), but
/// nobody may read that yet, as no part gives the right to. Until then there
/// never is a run.
@riverpod
PageRun? pageRun(Ref ref, AuthoringScope scope, skir.ResourceId page) => null;
