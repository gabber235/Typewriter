import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What happened to a resource, in one word, colored by what is wrong with it.
/// For a change its place already says enough.
class ReviewedWord extends StatelessWidget {
  const ReviewedWord(this.reviewed, {super.key});

  final ReviewedResource reviewed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final worst = reviewed.findings.firstOrNull?.severity;
    final (word, color) = switch (reviewed.kind) {
      _ when worst == skir.DiagnosticSeverity.error => (
        "Problem",
        colors.contentDanger,
      ),
      ReviewedKind.waiting => ("Waits", colors.contentWarning),
      _ when worst == skir.DiagnosticSeverity.warning => (
        "Warning",
        colors.contentWarning,
      ),
      ReviewedKind.added => ("New", colors.contentSuccess),
      ReviewedKind.removed => ("Removed", colors.contentDanger),
      ReviewedKind.changed ||
      ReviewedKind.same => ("", colors.contentSecondary),
    };
    return Text(
      word,
      style: context.theme.textTheme.labelMedium?.copyWith(color: color),
    );
  }
}

/// How many resources are new, changed and removed, in the colors of the marks
/// on them.
class ReviewTally extends StatelessWidget {
  const ReviewTally(this.resources, {super.key});

  final List<ReviewedResource> resources;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    int count(ReviewFocus focus) => resources.where(focus.admits).length;
    final added = count(ReviewFocus.added);
    final changed = count(ReviewFocus.changed);
    final removed = count(ReviewFocus.removed);
    final style = context.theme.textTheme.labelSmall;
    return Semantics(
      label: "$added new, $changed changed, $removed removed",
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          if (added > 0)
            Text(
              "+$added",
              style: style?.copyWith(color: colors.contentSuccess),
            ),
          if (changed > 0)
            Text(
              "$changed",
              style: style?.copyWith(color: colors.contentSecondary),
            ),
          if (removed > 0)
            Text(
              "−$removed",
              style: style?.copyWith(color: colors.contentDanger),
            ),
        ],
      ),
    );
  }
}

/// One thing that is wrong, which leads to where it is.
class FindingRow extends StatelessWidget {
  const FindingRow(this.finding, {required this.openLocation, super.key});

  final RealmChangesFinding finding;
  final void Function(skir.ValueLocation) openLocation;

  @override
  Widget build(BuildContext context) {
    final primary = finding.primary;
    final colors = context.colors;
    return Pressable(
      radius: context.shapes.medium,
      onPressed: primary == null ? null : () => openLocation(primary),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: context.spacing.space2,
          vertical: 6,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: context.spacing.space2,
          children: [
            switch (finding.severity) {
              skir.DiagnosticSeverity.error ||
              skir.DiagnosticSeverity.warning => ProblemSign(
                severe: finding.severity == skir.DiagnosticSeverity.error,
                size: 16,
                on: Surface.colorOf(context),
              ),
              _ => Icon(
                Icons.info_outline_rounded,
                size: 16,
                color: colors.contentSecondary,
              ),
            },
            Expanded(
              child: FormulaWords(
                finding.message,
                style: context.theme.textTheme.bodySmall?.copyWith(
                  color: colors.contentPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
