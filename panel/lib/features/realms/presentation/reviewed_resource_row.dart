import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// One resource in the changes of a realm. It says in a word what happened to
/// it, and opens to what is wrong with it and to every field that changed.
class ReviewedResourceRow extends HookWidget {
  const ReviewedResourceRow({
    required this.reviewed,
    required this.document,
    required this.openLocation,
    super.key,
  });

  final ReviewedResource reviewed;

  /// The realm as it is now, or null while that still loads.
  final AuthoringDocument? document;
  final void Function(skir.ValueLocation) openLocation;

  /// How many findings a person reads without opening the row.
  static const _told = 3;

  @override
  Widget build(BuildContext context) {
    final document = this.document;
    final now = document?.resource(reviewed.id);
    final before = reviewed.published?.record;
    final differences = useMemoized(
      () => now == null || before == null || reviewed.kind == .removed
          ? const <FieldDifference>[]
          : differencesBetween(before, now),
      [now, before, reviewed.kind],
    );
    final appearance = document == null
        ? null
        : resourceAppearanceIn(document.catalog, document, reviewed.id) ??
              (before == null ? null : document.catalog.appearanceOf(before));
    final findings = reviewed.findings;
    void open() => openLocation(
      skir.ValueLocation(
        resource: reviewed.id,
        path: skir.ValuePath(segments: const []),
      ),
    );
    final leads = reviewed.kind != .removed;
    return ReviewRow(
      icon: ResourceIcon(
        icon: appearance?.icon,
        color: context.colors.contentSecondary,
      ),
      title:
          appearance?.label ??
          (document == null ? "Loading" : "Removed resource"),
      detail: switch (findings) {
        [_, ...] => [
          for (final finding in findings.take(_told)) finding.message,
          if (findings.length > _told) "And ${findings.length - _told} more",
        ].join("\n"),
        [] when differences.isNotEmpty => _placesOf(differences),
        // What it is made of changed, and nothing in it.
        [] when reviewed.kind == .changed && now != null =>
          "Something it uses changed",
        [] => null,
      },
      trailing: _Kind(reviewed.kind, worst: findings.firstOrNull?.severity),
      onPressed: switch (findings) {
        [RealmChangesFinding(:final primary?)] => () => openLocation(primary),
        _ => leads ? open : null,
      },
      unfolds: findings.length < 2 && differences.isEmpty
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final finding in findings)
                  _FindingLine(finding, openLocation: openLocation),
                for (final difference in differences)
                  _DifferenceLine(
                    difference,
                    document: document!,
                    onPressed: () => openLocation(
                      skir.ValueLocation(
                        resource: reviewed.id,
                        path: difference.path,
                      ),
                    ),
                  ),
                if (leads)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Button(
                      label: "Open ${appearance?.label ?? "it"}",
                      strength: ButtonStrength.plain,
                      size: ButtonSize.small,
                      onPressed: open,
                    ),
                  ),
              ],
            ),
    );
  }

  static String _placesOf(List<FieldDifference> differences) {
    final places = {for (final it in differences) it.field}.toList();
    return switch (places) {
      [final only] => only,
      [final one, final other] => "$one and ${other.toLowerCase()}",
      [final one, final other, ...] =>
        "$one, ${other.toLowerCase()} and ${places.length - 2} more",
      [] => "",
    };
  }
}

/// What happened to a resource, in one word, colored by what is wrong with it.
class _Kind extends StatelessWidget {
  const _Kind(this.kind, {required this.worst});

  final ReviewedKind kind;
  final skir.DiagnosticSeverity? worst;

  @override
  Widget build(BuildContext context) {
    final (word, color) = switch (kind) {
      _ when worst == skir.DiagnosticSeverity.error => (
        "Problem",
        context.colors.contentDanger,
      ),
      ReviewedKind.waiting => ("Waits", context.colors.contentWarning),
      _ when worst == skir.DiagnosticSeverity.warning => (
        "Warning",
        context.colors.contentWarning,
      ),
      ReviewedKind.added => ("New", context.colors.contentSuccess),
      // What of it changed is told below its name.
      ReviewedKind.changed => ("", context.colors.contentSecondary),
      ReviewedKind.removed => ("Removed", context.colors.contentDanger),
      ReviewedKind.same => ("", context.colors.contentSecondary),
    };
    return Text(
      word,
      style: context.theme.textTheme.labelMedium?.copyWith(color: color),
    );
  }
}

/// One thing that is wrong, which leads to where it is.
class _FindingLine extends StatelessWidget {
  const _FindingLine(this.finding, {required this.openLocation});

  final RealmChangesFinding finding;
  final void Function(skir.ValueLocation) openLocation;

  @override
  Widget build(BuildContext context) {
    final primary = finding.primary;
    final (icon, color) = switch (finding.severity) {
      skir.DiagnosticSeverity.error => (
        Icons.error_outline_rounded,
        context.colors.danger,
      ),
      skir.DiagnosticSeverity.warning => (
        Icons.warning_amber_rounded,
        context.colors.warning,
      ),
      _ => (Icons.info_outline_rounded, context.colors.contentSecondary),
    };
    return Pressable(
      radius: context.shapes.medium,
      onPressed: primary == null ? null : () => openLocation(primary),
      child: Padding(
        padding: EdgeInsets.all(context.spacing.space2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: context.spacing.space2,
          children: [
            Icon(icon, size: 16, color: color),
            Expanded(
              child: Text(
                finding.message,
                style: context.theme.textTheme.bodySmall?.copyWith(
                  color: context.colors.contentPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One field, as it was and as it is. It leads to the field.
class _DifferenceLine extends StatelessWidget {
  const _DifferenceLine(
    this.difference, {
    required this.document,
    required this.onPressed,
  });

  final FieldDifference difference;
  final AuthoringDocument document;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final texts = context.theme.textTheme;
    final before = difference.before?.describe(document);
    final after = difference.after?.describe(document);
    Widget value(String text, Color color, {required bool gone}) => Container(
      padding: EdgeInsets.symmetric(horizontal: context.spacing.space1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: context.shapes.smallBorderRadius,
      ),
      child: Text(
        text,
        maxLines: 4,
        overflow: TextOverflow.ellipsis,
        style: texts.bodySmall?.copyWith(
          color: gone
              ? context.colors.contentSecondary
              : context.colors.contentPrimary,
          decoration: gone ? TextDecoration.lineThrough : null,
        ),
      ),
    );
    return Pressable(
      radius: context.shapes.medium,
      onPressed: onPressed,
      child: Padding(
        padding: EdgeInsets.all(context.spacing.space2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: context.spacing.space1,
          children: [
            Text(
              difference.names.join(", "),
              style: texts.labelMedium?.copyWith(
                color: context.colors.contentSecondary,
              ),
            ),
            if (before != null && before == after)
              Text(
                "The order changed",
                style: texts.bodySmall?.copyWith(
                  color: context.colors.contentPrimary,
                ),
              )
            else ...[
              if (before != null)
                value(before, context.colors.danger, gone: true),
              if (after != null)
                value(after, context.colors.success, gone: false),
            ],
          ],
        ),
      ),
    );
  }
}
