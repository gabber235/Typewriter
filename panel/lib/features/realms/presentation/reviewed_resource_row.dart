import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// One resource in a small review. It says in a word what happened to it, and
/// opens to what is wrong with it and to every field that changed.
class ReviewedResourceRow extends StatelessWidget {
  const ReviewedResourceRow({
    required this.reviewed,
    required this.review,
    required this.openLocation,
    super.key,
  });

  final ReviewedResource reviewed;
  final RealmReview review;
  final void Function(skir.ValueLocation) openLocation;

  /// How many findings a person reads without opening the row.
  static const _told = 3;

  @override
  Widget build(BuildContext context) {
    final differences = reviewed.kind == .changed
        ? review.differencesOf(reviewed)
        : const <FieldDifference>[];
    final findings = reviewed.findings;
    final leads = reviewed.kind != .removed;
    final parts = reviewed.kind == .changed
        ? review.partsOf(reviewed)
        : const <ToldPart>[];
    // One small change needs no opening to be read.
    final only = switch (parts) {
      [ToldPart(texts: [], values: [final value])] when findings.isEmpty =>
        value,
      _ => null,
    };
    final unfolds = findings.length > _told || parts.isNotEmpty && only == null;
    Widget row(RealmChangesFinding finding) =>
        FindingRow(finding, openLocation: openLocation);
    void open() =>
        openLocation(findings.firstOrNull?.primary ?? reviewed.id.whole);
    return ReviewRow(
      icon: ResourceIcon(
        icon: review.appearanceOf(reviewed.id)?.icon,
        color: context.colors.contentSecondary,
      ),
      title: review.labelOf(reviewed.id),
      detail: switch (differences) {
        // What is wrong with it matters more than where it changed.
        _ when findings.isNotEmpty => null,
        [_, ...] => _placesOf(differences),
        // What it is made of changed, and nothing in it.
        [] when reviewed.kind == .changed && review.document != null =>
          "Something it uses changed",
        [] => null,
      },
      trailing: switch (only) {
        final only? => ValueChange(only, kind: reviewed.kind),
        null when findings.isEmpty => ReviewedWord(reviewed),
        null when findings.length > _told => Text(
          "${findings.length} ${reviewed.isBroken ? "problems" : "warnings"}",
          style: context.theme.textTheme.labelMedium?.copyWith(
            color: reviewed.isBroken
                ? context.colors.contentDanger
                : context.colors.contentWarning,
          ),
        ),
        null => null,
      },
      action: unfolds && leads
          ? Button.icon(
              label: "Open",
              icon: const Icon(Icons.arrow_outward_rounded),
              strength: ButtonStrength.plain,
              size: ButtonSize.small,
              onPressed: open,
            )
          : null,
      onPressed: leads || findings.isNotEmpty ? open : null,
      below: findings.isEmpty
          ? null
          : Column(children: [...findings.take(_told).map(row)]),
      unfolds: !unfolds
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 2,
              children: [
                ...findings.skip(_told).map(row),
                for (final part in parts)
                  ChangedPart(
                    part: part,
                    kind: reviewed.kind,
                    onPressed: (it) => openLocation(it.locationIn(reviewed)),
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

extension WholeResource on skir.ResourceId {
  /// The resource itself, and nothing in it.
  skir.ValueLocation get whole => skir.ValueLocation(
    resource: this,
    path: skir.ValuePath(segments: const []),
  );
}
