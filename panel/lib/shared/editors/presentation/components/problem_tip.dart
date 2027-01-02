import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Tells what is wrong with [child] while a person points at it: a warm card,
/// with the names of a formula written as they are in the formula.
///
/// Without [problems] it says only the [title], as any [Tooltip] does.
class ProblemTip extends StatelessWidget {
  const ProblemTip({
    required this.problems,
    required this.child,
    this.title,
    this.state,
    this.trigger = TooltipTriggerMode.longPress,
    this.excludeFromSemantics = false,
    super.key,
  });

  final List<PortablePresentationDiagnostic> problems;

  /// What it says above the problems, such as a name the child cut off.
  final String? title;
  final GlobalKey<RawTooltipState>? state;
  final TooltipTriggerMode trigger;
  final bool excludeFromSemantics;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final message = [?title, ?problemWords(problems)].join("\n");
    if (problems.isEmpty) return Tooltip(message: message, child: child);
    final ground = ProblemGround.of(context, severe: problems.areSevere);
    return Tooltip(
      message: message,
      state: state,
      trigger: trigger,
      excludeFromSemantics: excludeFromSemantics,
      look: TooltipLook(
        card: PointingCardLook(fill: ground.color),
        padding: const EdgeInsets.fromLTRB(10, 9, 14, 10),
      ),
      words: Surface(
        color: ground.color,
        foreground: ground.content,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            if (title case final title?)
              Text(
                title,
                style: context.theme.textTheme.labelLarge?.strong.copyWith(
                  color: ground.content,
                ),
              ),
            for (final (message, severe) in problems.told)
              ProblemLine(message, severe: severe),
          ],
        ),
      ),
      child: child,
    );
  }
}

/// One thing that is wrong, with a sign in the color of its words.
class ProblemLine extends StatelessWidget {
  const ProblemLine(
    this.message, {
    this.severe = true,
    this.style,
    this.maxLines,
    super.key,
  });

  final String message;
  final bool severe;
  final TextStyle? style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final style = context.theme.textTheme.bodyMedium!
        .copyWith(height: 1.35, color: Surface.foregroundOf(context))
        .merge(this.style);
    final line =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) * style.height!;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space2,
      children: [
        SizedBox(
          height: line,
          child: Center(
            child: Icon(
              severe
                  ? Icons.error_outline_rounded
                  : Icons.warning_amber_rounded,
              size: 16,
              color: style.color,
            ),
          ),
        ),
        Flexible(
          child: FormulaWords(message, style: style, maxLines: maxLines),
        ),
      ],
    );
  }
}

extension ProblemsTold on List<PortablePresentationDiagnostic> {
  bool get areSevere =>
      any((it) => it.severity == skir.DiagnosticSeverity.error);

  /// What they say away from their fields, each once and the worst first, and
  /// whether it is severe.
  List<(String, bool)> get told {
    final severity = <String, bool>{};
    for (final problem in this) {
      final severe = problem.severity == skir.DiagnosticSeverity.error;
      severity.update(
        problem.toldAway,
        (before) => before || severe,
        ifAbsent: () => severe,
      );
    }
    return [
      for (final wanted in [true, false])
        for (final MapEntry(:key, :value) in severity.entries)
          if (value == wanted) (key, value),
    ];
  }
}

/// What [problems] say away from their fields, each once, or null without any.
String? problemWords(List<PortablePresentationDiagnostic> problems) =>
    problems.told.map((it) => it.$1.replaceAll("`", "")).join("\n").nullIfEmpty;
