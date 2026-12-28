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
    required this.scroll,
    this.leading,
    super.key,
  });

  final ReviewLine line;
  final RealmReview review;
  final void Function(skir.ValueLocation) openLocation;
  final ScrollController scroll;

  /// Goes before the name, such as the way back to the list.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final rows = useMemoized(() => _rowsOf(line), [review, line.id, line]);
    final space = context.spacing;
    final beside =
        review.document != null &&
        line.resources.any((it) => it.kind == ReviewedKind.changed);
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
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              space.space2,
              space.space1,
              space.space2,
              space.space2,
            ),
            child: FocusArea(
              child: CustomScrollView(
                controller: scroll,
                slivers: [
                  if (line case ReviewedLine(:final reviewed))
                    SliverList.builder(
                      itemCount: reviewed.findings.length,
                      itemBuilder: (context, index) => FindingRow(
                        reviewed.findings[index],
                        openLocation: openLocation,
                      ),
                    ),
                  if (beside) const PinnedHeaderSliver(child: _Columns()),
                  SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, index) => _row(context, rows[index]),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<_DetailRow> _rowsOf(ReviewLine line) => [
    for (final reviewed in line.resources) ...[
      if (line is! ReviewedLine) ...[
        _ResourceRow(reviewed),
        for (final finding in reviewed.findings) _FindingRow(finding),
      ],
      ..._fieldsOf(reviewed),
    ],
  ];

  Iterable<_DetailRow> _fieldsOf(ReviewedResource reviewed) sync* {
    final differences = review.differencesOf(reviewed);
    if (differences.isEmpty) {
      if (reviewed.kind == ReviewedKind.changed) {
        yield const _NoteRow("Something it uses changed");
      }
      return;
    }
    var part = "";
    for (final difference in differences) {
      final names = difference.names;
      final of = names.take(names.length - 1).join(", ");
      if (of != part && of.isNotEmpty) yield _PartRow(of);
      part = of;
      yield _FieldRow(reviewed, difference);
    }
  }

  Widget _row(BuildContext context, _DetailRow row) {
    final space = context.spacing;
    final texts = context.theme.textTheme;
    return switch (row) {
      _ResourceRow(:final reviewed) => Padding(
        padding: EdgeInsets.only(top: space.space3),
        child: Pressable(
          radius: context.shapes.medium,
          onPressed: reviewed.kind == ReviewedKind.removed
              ? null
              : () => openLocation(reviewed.id.whole),
          child: Padding(
            padding: EdgeInsets.all(space.space2),
            child: Row(
              spacing: space.space2,
              children: [
                ResourceIcon(
                  icon: review.appearanceOf(reviewed.id)?.icon,
                  size: 18,
                  color: context.colors.contentSecondary,
                ),
                Expanded(
                  child: Text(
                    review.labelOf(reviewed.id),
                    style: texts.titleSmall?.copyWith(
                      color: context.colors.contentPrimary,
                    ),
                  ),
                ),
                ReviewedWord(reviewed),
              ],
            ),
          ),
        ),
      ),
      _FindingRow(:final finding) => FindingRow(
        finding,
        openLocation: openLocation,
      ),
      _PartRow(:final name) => Padding(
        padding: EdgeInsets.fromLTRB(space.space2, space.space3, 0, 2),
        child: Text(
          name,
          style: texts.labelMedium?.copyWith(
            color: context.colors.contentPrimary,
          ),
        ),
      ),
      _NoteRow(:final text) => Padding(
        padding: EdgeInsets.symmetric(horizontal: space.space2, vertical: 6),
        child: Text(
          text,
          style: texts.bodySmall?.copyWith(
            color: context.colors.contentSecondary,
          ),
        ),
      ),
      _FieldRow(:final reviewed, :final difference) => FieldDifferenceRow(
        difference: difference,
        document: review.document!,
        name: difference.names.last,
        onPressed: reviewed.kind == ReviewedKind.removed
            ? null
            : () => openLocation(
                skir.ValueLocation(
                  resource: reviewed.id,
                  path: difference.path,
                ),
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
      ReviewHeadingLine() => null,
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

/// Names the columns of the [FieldDifferenceRow]s below, where they have them.
class _Columns extends StatelessWidget {
  const _Columns();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final space = context.spacing;
      final width = constraints.maxWidth;
      if (width < FieldDifferenceRow.beside) return const SizedBox.shrink();
      Widget name(String text) => Text(
        text,
        maxLines: 1,
        style: context.theme.textTheme.labelSmall?.copyWith(
          color: context.colors.contentSecondary,
        ),
      );
      return Container(
        color: Surface.colorOf(context),
        padding: EdgeInsets.symmetric(
          horizontal: space.space2,
          vertical: space.space1,
        ),
        child: Row(
          spacing: space.space4,
          children: [
            SizedBox(
              width: FieldDifferenceRow.nameWidth(width - 2 * space.space2),
            ),
            Expanded(child: name("Players have")),
            Expanded(child: name("After you publish")),
          ],
        ),
      );
    },
  );
}

sealed class _DetailRow {
  const _DetailRow();
}

final class _ResourceRow extends _DetailRow {
  const _ResourceRow(this.reviewed);
  final ReviewedResource reviewed;
}

final class _FindingRow extends _DetailRow {
  const _FindingRow(this.finding);
  final RealmChangesFinding finding;
}

/// The part of a resource the fields below it are in.
final class _PartRow extends _DetailRow {
  const _PartRow(this.name);
  final String name;
}

final class _FieldRow extends _DetailRow {
  const _FieldRow(this.reviewed, this.difference);
  final ReviewedResource reviewed;
  final FieldDifference difference;
}

final class _NoteRow extends _DetailRow {
  const _NoteRow(this.text);
  final String text;
}
