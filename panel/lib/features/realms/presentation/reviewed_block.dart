import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// A part of the differences on a surface of its own, so that every resource
/// is one thing to look at.
class ReviewBlock extends StatelessWidget {
  const ReviewBlock({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: context.spacing.space2),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.colors.surfaceRaised,
        borderRadius: context.shapes.mediumBorderRadius,
      ),
      child: Surface(
        color: context.colors.surfaceRaised,
        child: Padding(
          padding: EdgeInsets.all(context.spacing.space2),
          child: child,
        ),
      ),
    ),
  );
}

/// One resource among others of the same page: its name, what is wrong with it
/// and the first of what changed in it.
class ReviewedBlock extends StatelessWidget {
  const ReviewedBlock({
    required this.reviewed,
    required this.review,
    required this.openLocation,
    required this.onMore,
    super.key,
  });

  final ReviewedResource reviewed;
  final RealmReview review;
  final void Function(skir.ValueLocation) openLocation;

  /// Goes to everything that changed in it.
  final VoidCallback onMore;

  /// The most parts of one resource, so that it never hides the next.
  static const _most = 3;

  @override
  Widget build(BuildContext context) {
    final space = context.spacing;
    final colors = context.colors;
    final texts = context.theme.textTheme;
    final gone = reviewed.kind == ReviewedKind.removed;
    final parts = review.partsOf(reviewed);
    final hidden = parts.skip(_most).map((it) => it.length).sum;
    final title = Pressable(
      radius: context.shapes.small,
      onPressed: gone ? null : () => openLocation(reviewed.id.whole),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: space.space2,
          vertical: space.space1,
        ),
        child: Row(
          spacing: space.space2,
          children: [
            ResourceIcon(
              icon: review.appearanceOf(reviewed.id)?.icon,
              size: 16,
              color: colors.contentSecondary,
            ),
            Expanded(
              child: Text(
                review.labelOf(reviewed.id),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: texts.labelLarge?.copyWith(color: colors.contentPrimary),
              ),
            ),
            ReviewedWord(reviewed),
            if (!gone)
              Icon(
                Icons.arrow_outward_rounded,
                size: 16,
                color: colors.contentSecondary,
              ),
          ],
        ),
      ),
    );
    final body = [
      for (final finding in reviewed.findings)
        FindingRow(finding, openLocation: openLocation),
      if (parts.isEmpty && reviewed.kind == ReviewedKind.changed)
        const ReviewNote("Something it uses changed"),
      for (final part in parts.take(_most))
        ChangedPart(
          part: part,
          kind: reviewed.kind,
          onPressed: gone
              ? null
              : (it) => openLocation(it.locationIn(reviewed)),
        ),
      if (hidden > 0)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Button(
            label: "$hidden more ${hidden == 1 ? "field" : "fields"}",
            strength: ButtonStrength.plain,
            size: ButtonSize.small,
            onPressed: onMore,
          ),
        ),
    ];
    return ReviewBlock(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: [title, ...body],
      ),
    );
  }
}

/// A sentence where there are no differences to show.
class ReviewNote extends StatelessWidget {
  const ReviewNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: context.spacing.space2,
      vertical: 3,
    ),
    child: Text(
      text,
      style: context.theme.textTheme.bodySmall?.copyWith(
        color: context.colors.contentSecondary,
      ),
    ),
  );
}

extension DifferencePlace on FieldDifference {
  skir.ValueLocation locationIn(ReviewedResource reviewed) =>
      skir.ValueLocation(resource: reviewed.id, path: path);
}
