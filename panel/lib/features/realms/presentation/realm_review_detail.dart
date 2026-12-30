import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Everything that changed in what one line of a review stands for: one
/// resource, or every resource of a page or a book below each other.
class RealmReviewDetail extends HookWidget {
  const RealmReviewDetail({
    required this.line,
    required this.review,
    required this.openLocation,
    required this.onChosen,
    required this.scroll,
    this.leading,
    super.key,
  });

  final ReviewLine line;
  final RealmReview review;
  final void Function(skir.ValueLocation) openLocation;

  /// Goes to one of the resources of a page or a book.
  final ValueChanged<ReviewedResource> onChosen;
  final ScrollController scroll;

  /// Goes before the name, such as the way back to the list.
  final Widget? leading;

  /// The most parts of one resource that go together in a block.
  static const _together = 6;

  @override
  Widget build(BuildContext context) {
    final rows = useMemoized(_rowsOf, [review, line.id, line]);
    final space = context.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            space.space4,
            space.space3,
            space.space3,
            space.space2,
          ),
          child: _title(context),
        ),
        Expanded(
          child: FocusArea(
            child: ListView.builder(
              controller: scroll,
              padding: EdgeInsets.symmetric(horizontal: space.space2),
              itemCount: rows.length,
              itemBuilder: (context, index) => _row(context, rows[index]),
            ),
          ),
        ),
      ],
    );
  }

  List<_DetailRow> _rowsOf() {
    if (line case ReviewedLine(:final reviewed)) {
      final parts = review.partsOf(reviewed);
      return [
        if (reviewed.findings.isNotEmpty) _FindingsRow(reviewed.findings),
        if (parts.isEmpty && reviewed.kind == ReviewedKind.changed)
          const _NoteRow("Something it uses changed"),
        if (parts.length <= _together) ...[
          if (parts.isNotEmpty) _PartsRow(reviewed, parts),
        ] else
          for (final part in parts) _PartsRow(reviewed, [part]),
      ];
    }
    skir.ResourceId? pageOf(ReviewedResource it) => review.placeOf(it.id).page;
    final several = line.resources.map(pageOf).toSet().length > 1;
    skir.ResourceId? page;
    return [
      for (final MapEntry(key: around, value: resources)
          in line.resources.groupListsBy(pageOf).entries) ...[
        if (several && (page = around) != null) _PlaceRow(page!),
        for (final reviewed in resources) _ResourceRow(reviewed),
      ],
    ];
  }

  Widget _row(BuildContext context, _DetailRow row) {
    final space = context.spacing;
    return switch (row) {
      _PlaceRow(:final place) => Padding(
        padding: EdgeInsets.fromLTRB(
          space.space2,
          space.space3,
          space.space2,
          space.space2,
        ),
        child: Text(
          review.labelOf(place),
          style: context.theme.textTheme.titleSmall?.copyWith(
            color: context.colors.contentPrimary,
          ),
        ),
      ),
      _ResourceRow(:final reviewed) => ReviewedBlock(
        reviewed: reviewed,
        review: review,
        openLocation: openLocation,
        onMore: () => onChosen(reviewed),
      ),
      _FindingsRow(:final findings) => ReviewBlock(
        child: Column(
          children: [
            for (final finding in findings)
              FindingRow(finding, openLocation: openLocation),
          ],
        ),
      ),
      _NoteRow(:final text) => ReviewNote(text),
      _PartsRow(:final reviewed, :final parts) => ReviewBlock(
        child: Column(
          spacing: space.space1,
          children: [
            for (final part in parts)
              ChangedPart(
                part: part,
                kind: reviewed.kind,
                onPressed: reviewed.kind == ReviewedKind.removed
                    ? null
                    : (it) => openLocation(it.locationIn(reviewed)),
              ),
          ],
        ),
      ),
    };
  }

  Widget _title(BuildContext context) {
    final texts = context.theme.textTheme;
    final line = this.line;
    final id = switch (line) {
      ReviewedLine(:final reviewed) => reviewed.id,
      ReviewPlaceLine(:final place) => place,
      ReviewHeadingLine() || ReviewGapLine() => null,
    };
    final (:book, :page) = id == null
        ? (book: null, page: null)
        : review.placeOf(id);
    final around = [
      for (final it in [book, page])
        if (it != null && it != id) review.labelOf(it),
    ];
    final said = switch (line) {
      ReviewedLine(:final reviewed) => switch ((
        reviewed.kind,
        review.differencesOf(reviewed).length,
      )) {
        (ReviewedKind.added, _) => "New",
        (ReviewedKind.removed, _) => "Removed",
        (ReviewedKind.waiting, _) => "Waits for a fix",
        (_, 0) => null,
        (_, 1) => "1 field changed",
        (_, final count) => "$count fields changed",
      },
      _ =>
        "${line.resources.length} "
            "${line.resources.length == 1 ? "change" : "changes"}",
    };
    final leads =
        id != null &&
        (line is! ReviewedLine || line.reviewed.kind != ReviewedKind.removed) &&
        review.document?.resource(id) != null;
    return Row(
      children: [
        ?leading,
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                id == null ? "Not in a book" : review.labelOf(id),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: texts.titleMedium?.copyWith(
                  color: context.colors.contentPrimary,
                ),
              ),
              Text(
                [
                  ?said,
                  if (around.isNotEmpty) "in ${around.join(" › ")}",
                ].join(" "),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: texts.bodySmall?.copyWith(
                  color: context.colors.contentSecondary,
                ),
              ),
            ],
          ),
        ),
        if (leads)
          Button(
            label: "Open",
            icon: const Icon(Icons.arrow_outward_rounded),
            size: ButtonSize.small,
            onPressed: () => openLocation(id.whole),
          ),
      ],
    );
  }
}

sealed class _DetailRow {
  const _DetailRow();
}

/// The page the resources below it are on.
final class _PlaceRow extends _DetailRow {
  const _PlaceRow(this.place);
  final skir.ResourceId place;
}

final class _ResourceRow extends _DetailRow {
  const _ResourceRow(this.reviewed);
  final ReviewedResource reviewed;
}

final class _FindingsRow extends _DetailRow {
  const _FindingsRow(this.findings);
  final List<RealmChangesFinding> findings;
}

final class _PartsRow extends _DetailRow {
  const _PartsRow(this.reviewed, this.parts);
  final ReviewedResource reviewed;
  final List<ToldPart> parts;
}

final class _NoteRow extends _DetailRow {
  const _NoteRow(this.text);
  final String text;
}
