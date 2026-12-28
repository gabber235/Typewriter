import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// One field, as it was and as it is. It leads to the field.
///
/// A text of which a part changed stands there once, with the words that went
/// and came marked in it. Other values stand beside each other, or below each
/// other where there is little room.
class FieldDifferenceRow extends StatelessWidget {
  const FieldDifferenceRow({
    required this.difference,
    required this.document,
    required this.onPressed,
    this.name,
    super.key,
  });

  final FieldDifference difference;
  final AuthoringDocument document;
  final VoidCallback? onPressed;

  /// What to call it, where what is around it already names the rest.
  final String? name;

  /// The narrowest row that fits the name, the old and the new side by side.
  static const beside = 520.0;

  /// The room for the names, so all rows line up.
  static double nameWidth(double width) => (width * 0.26).clamp(130, 210);

  @override
  Widget build(BuildContext context) {
    final before = difference.before?.describe(document);
    final after = difference.after?.describe(document);
    final name = Text(
      this.name ?? difference.names.join(", "),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: context.theme.textTheme.bodySmall?.copyWith(
        color: context.colors.contentSecondary,
      ),
    );
    // Half a number means nothing, so only texts are compared by word.
    final pieces = switch ((
      difference.before?.authoredPayload,
      difference.after?.authoredPayload,
    )) {
      (
        skir.DataValue_stringValueWrapper(value: final old),
        skir.DataValue_stringValueWrapper(value: final now),
      )
          when old != now && old.isNotEmpty && now.isNotEmpty =>
        textDifference(old, now),
      _ => null,
    };
    final whole = pieces?.any((it) => it.change == TextChange.kept) ?? false;
    final old = before == null
        ? null
        : MarkedText([TextPiece(TextChange.removed, before)]);
    final now = after == null
        ? null
        : MarkedText([TextPiece(TextChange.added, after)]);
    final Widget? one = before != null && before == after
        ? Text(
            "The order changed",
            style: context.theme.textTheme.bodySmall?.copyWith(
              color: context.colors.contentPrimary,
            ),
          )
        : whole
        ? MarkedText(pieces!)
        : before == null
        ? now
        : after == null
        ? old
        : null;
    final space = context.spacing;
    return Pressable(
      radius: context.shapes.medium,
      onPressed: onPressed,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: space.space2, vertical: 6),
        child: LayoutBuilder(
          builder: (context, constraints) =>
              constraints.maxWidth + 2 * space.space2 < beside
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 2,
                  children: [
                    name,
                    ?one,
                    if (one == null) ...[?old, ?now],
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: space.space4,
                  children: [
                    SizedBox(
                      width: nameWidth(constraints.maxWidth),
                      child: name,
                    ),
                    if (one != null)
                      Expanded(child: one)
                    else ...[
                      Expanded(child: old!),
                      Expanded(child: now!),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

/// A text with what went struck through and what came marked.
class MarkedText extends StatelessWidget {
  const MarkedText(this.pieces, {super.key});

  final List<TextPiece> pieces;

  /// The field itself shows the rest of a longer text.
  static const _lines = 8;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = context.theme.textTheme.bodySmall?.copyWith(
      color: colors.contentPrimary,
      fontSize: 13,
      height: 1.45,
    );
    TextStyle? marked(Color color, {bool gone = false}) => style?.copyWith(
      backgroundColor: color.withValues(
        alpha: context.isDarkMode ? 0.24 : 0.16,
      ),
      color: gone ? colors.contentSecondary : colors.contentPrimary,
      decoration: gone ? TextDecoration.lineThrough : null,
      decorationColor: colors.contentSecondary,
    );
    return Text.rich(
      TextSpan(
        children: [
          for (final (index, piece) in pieces.indexed) ...[
            // What went and what came would read as one word.
            if (piece.change == TextChange.added &&
                index > 0 &&
                pieces[index - 1].change == TextChange.removed)
              const TextSpan(text: "\u2009"),
            TextSpan(
              text: piece.change == TextChange.skipped ? " … " : piece.text,
              style: switch (piece.change) {
                TextChange.kept => null,
                TextChange.skipped => style?.copyWith(
                  color: colors.contentSecondary,
                ),
                TextChange.removed => marked(colors.danger, gone: true),
                TextChange.added => marked(colors.success),
              },
            ),
          ],
        ],
      ),
      maxLines: _lines,
      overflow: TextOverflow.ellipsis,
      semanticsLabel: [
        for (final piece in pieces)
          switch (piece.change) {
            TextChange.kept => piece.text,
            TextChange.skipped => "…",
            TextChange.removed => "removed: ${piece.text},",
            TextChange.added => "added: ${piece.text},",
          },
      ].join(" "),
      style: style,
    );
  }
}
