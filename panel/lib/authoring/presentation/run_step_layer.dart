import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Tells on an entry what it did for the player that is followed: under it what
/// it came to and how long ago, and all about it while a person points at it.
/// Without a [step] it is only [child].
///
/// It is painted on the [GraphFilm] with the entry, so its words are white.
class RunStepLayer extends StatelessWidget {
  const RunStepLayer({
    required this.step,
    required this.child,
    required this.nameOf,
    this.problems = const [],
    super.key,
  });

  final RunStep? step;

  /// What other entries are called.
  final String? Function(skir.ResourceId entry) nameOf;

  /// What is wrong with the entry, which its own tip tells otherwise.
  final List<PortablePresentationDiagnostic> problems;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final step = this.step;
    final told = Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        TooltipVisibility(visible: step == null, child: child),
        PositionedDirectional(
          top: 0,
          bottom: 0,
          start: 4,
          end: 0,
          child: IgnorePointer(
            child: Slide(
              position: const AlwaysStoppedAnimation(Offset(0, 1)),
              child: ComesAndGoes(
                child: step == null
                    ? null
                    : Align(
                        key: ValueKey((step.shown, step.state)),
                        alignment: AlignmentDirectional.topStart,
                        child: OverflowBox(
                          alignment: AlignmentDirectional.topStart,
                          fit: OverflowBoxFit.deferToChild,
                          maxHeight: double.infinity,
                          child: _Under(step),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
    return Tooltip(
      message: step == null ? "" : step.told(clock.now()),
      look: TooltipLook(
        card: const PointingCardLook(fill: FilmColors.card),
        padding: EdgeInsets.symmetric(
          horizontal: context.spacing.space4,
          vertical: context.spacing.space3,
        ),
      ),
      words: step == null
          ? null
          : _Told(step: step, nameOf: nameOf, problems: problems),
      child: told,
    );
  }
}

/// Words that depend on what time it is, and stay true as it passes.
class _Passing extends HookWidget {
  const _Passing(this.words, {required this.since, this.style});

  final String Function(DateTime now) words;

  /// What it counts from. All that count from it tick together.
  final DateTime since;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final now = clock.now();
    const second = Duration.microsecondsPerSecond;
    final passed = now.difference(since).inMicroseconds % second;
    useRefreshAt(
      now.add(Duration(microseconds: second - passed)),
      now: clock.now,
    );
    return Text(words(now), style: style);
  }
}

class _Under extends StatelessWidget {
  const _Under(this.step);

  final RunStep step;

  @override
  Widget build(BuildContext context) {
    final style = context.theme.textTheme.bodySmall!.copyWith(
      fontSize: 12,
      height: 1.3,
      color: AccentGround.sign,
    );
    return Padding(
      padding: EdgeInsets.only(top: context.spacing.space1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (step.shown case final shown?)
            Text(
              shown,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          _Passing(
            step.saidShort,
            since: step.until ?? step.at,
            style: style.copyWith(
              color: AccentGround.sign.withValues(alpha: 0.72),
            ),
          ),
        ],
      ),
    );
  }
}

/// All that is known about one step.
class _Told extends StatelessWidget {
  const _Told({
    required this.step,
    required this.nameOf,
    required this.problems,
  });

  final RunStep step;
  final String? Function(skir.ResourceId entry) nameOf;
  final List<PortablePresentationDiagnostic> problems;

  @override
  Widget build(BuildContext context) {
    final text = context.theme.textTheme;
    final quiet = text.bodySmall!.copyWith(
      color: FilmColors.bone.withValues(alpha: 0.75),
      height: 1.4,
    );
    final plain = text.bodyMedium!.copyWith(
      color: FilmColors.bone,
      height: 1.35,
    );
    final light = switch (step.state) {
      RunStepState.failed => FilmColors.broken,
      _ => FilmColors.glow,
    };
    final from = switch (step.from) {
      final from? => nameOf(from),
      null => null,
    };
    return Surface(
      color: FilmColors.card,
      foreground: FilmColors.bone,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: context.spacing.space2,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (nameOf(step.entry) case final name?)
                Text(
                  name,
                  style: text.titleSmall!.copyWith(color: plain.color),
                ),
              _Passing(
                step.told,
                since: step.until ?? step.at,
                style: plain.strong.copyWith(color: light),
              ),
              if ((from, step.after) case (final from?, final after?))
                Text("${after.lasted} after $from", style: quiet),
            ],
          ),
          if (step.shown case final shown?) Text(shown, style: plain),
          if (step.gave.isNotEmpty)
            Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              children: [
                for (final MapEntry(key: part, value: gave)
                    in step.gave.entries)
                  TableRow(
                    children: [
                      Padding(
                        padding: EdgeInsetsDirectional.only(
                          end: context.spacing.space4,
                        ),
                        child: FormulaWords("`$part`", style: quiet),
                      ),
                      Text(
                        gave,
                        style: quiet.technical.copyWith(color: plain.color),
                      ),
                    ],
                  ),
              ],
            ),
          for (final (message, severe) in problems.told)
            ProblemLine(message, severe: severe, style: plain),
        ],
      ),
    );
  }
}

extension RunStepWords on RunStep {
  /// In as few words as there is room for under a card.
  String saidShort(DateTime now) => switch (state) {
    RunStepState.running => "Now, for ${_soFar(now)}",
    RunStepState.done => _ago(now),
    RunStepState.failed => "Went wrong ${_ago(now).toLowerCase()}",
  };

  String told(DateTime now) {
    final took = switch (until?.difference(at)) {
      final took? when took >= const Duration(milliseconds: 50) =>
        ", took ${took.lasted}",
      _ => "",
    };
    return switch (state) {
      RunStepState.running => "Runs now, for ${_soFar(now)}",
      RunStepState.done => "Ran ${_ago(now).toLowerCase()}$took",
      RunStepState.failed => "Went wrong ${_ago(now).toLowerCase()}$took",
    };
  }

  /// In whole seconds, as it counts on.
  String _soFar(DateTime now) =>
      Duration(seconds: now.difference(at).inSeconds).lasted;

  String _ago(DateTime now) {
    final passed = now.difference(until ?? at);
    return passed.inSeconds < 2
        ? "Just now"
        : passed.inSeconds < 60
        ? "${passed.inSeconds} seconds ago"
        : (until ?? at).describeRelativeTo(now: now).natural;
  }
}

extension LastedWords on Duration {
  /// How long something took, such as 0.4 s or 3 min.
  String get lasted => switch (inMilliseconds) {
    < 0 => "0 s",
    < 9950 => "${(inMilliseconds / 1000).toStringAsFixed(1)} s".replaceFirst(
      ".0 ",
      " ",
    ),
    < 60000 => "$inSeconds s",
    < 3600000 => "$inMinutes min",
    _ => "$inHours h",
  };
}
