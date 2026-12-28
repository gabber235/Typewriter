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
    final label = review.labelOf(reviewed.id);
    void open() => openLocation(reviewed.id.whole);
    return ReviewRow(
      icon: ResourceIcon(
        icon: review.appearanceOf(reviewed.id)?.icon,
        color: context.colors.contentSecondary,
      ),
      title: label,
      detail: switch (findings) {
        [_, ...] => [
          for (final finding in findings.take(_told)) finding.message,
          if (findings.length > _told) "And ${findings.length - _told} more",
        ].join("\n"),
        [] when differences.isNotEmpty => _placesOf(differences),
        // What it is made of changed, and nothing in it.
        [] when reviewed.kind == .changed && review.document != null =>
          "Something it uses changed",
        [] => null,
      },
      trailing: ReviewedWord(reviewed),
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
                  FindingRow(finding, openLocation: openLocation),
                for (final difference in differences)
                  FieldDifferenceRow(
                    difference: difference,
                    document: review.document!,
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
                      label: "Open $label",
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

extension WholeResource on skir.ResourceId {
  /// The resource itself, and nothing in it.
  skir.ValueLocation get whole => skir.ValueLocation(
    resource: this,
    path: skir.ValuePath(segments: const []),
  );
}
