import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// What changed in one part of a resource. Every change leads to its field.
///
/// The names stand in a column of their own. A longer text has the room beside
/// it, and values that take a word share one line.
class ChangedPart extends StatelessWidget {
  const ChangedPart({
    required this.part,
    required this.kind,
    required this.onPressed,
    super.key,
  });

  final ToldPart part;

  /// What happened to the whole resource. All of something new is new, so
  /// nothing in it needs a mark.
  final ReviewedKind kind;

  /// Null for what is gone, which has no field to lead to.
  final ValueChanged<FieldDifference>? onPressed;

  /// The narrowest place in which values share a line and texts stand beside
  /// each other.
  static const _roomy = 480.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final roomy = constraints.maxWidth >= _roomy;
      final names = roomy ? 112.0 : 84.0;
      final part = this.part;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 2,
        children: [
          for (final (index, text) in part.texts.indexed)
            _press(
              context,
              text,
              _Named(
                width: names,
                // The first text is what the part is about.
                name: index == 0 ? part.name ?? text.name : text.name,
                child: _TextChange(text, kind: kind, beside: roomy),
              ),
            ),
          if (part.values.isNotEmpty)
            if (roomy)
              _shared(context, names)
            else
              for (final value in part.values)
                _press(
                  context,
                  value,
                  _Named(
                    width: names,
                    name: [
                      if (part.texts.isEmpty) ?part.name,
                      value.name,
                    ].join(" "),
                    child: ValueChange(value, kind: kind),
                  ),
                ),
        ],
      );
    },
  );

  /// The values on one line, the first of them named in the column of names.
  Widget _shared(BuildContext context, double names) {
    final named = part.name != null || part.texts.isNotEmpty;
    return _Named(
      width: names,
      name: part.texts.isEmpty ? part.name ?? part.values.first.name : "",
      inset: true,
      child: Wrap(
        spacing: context.spacing.space3,
        children: [
          for (final (index, value) in part.values.indexed)
            _press(
              context,
              value,
              ValueChange(
                value,
                kind: kind,
                name: index > 0 || named ? value.name : null,
              ),
            ),
        ],
      ),
    );
  }

  Widget _press(BuildContext context, ToldChange change, Widget child) =>
      Pressable(
        radius: context.shapes.small,
        onPressed: switch (onPressed) {
          null => null,
          final lead => () => lead(change.difference),
        },
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.spacing.space2,
            vertical: 3,
          ),
          child: child,
        ),
      );
}

TextStyle _styleOf(BuildContext context, Color color) => context
    .theme
    .textTheme
    .bodySmall!
    .copyWith(color: color, fontSize: 13, height: 1.45);

/// A name in the column of names, with what it is about beside it.
class _Named extends StatelessWidget {
  const _Named({
    required this.width,
    required this.name,
    required this.child,
    this.inset = false,
  });

  final double width;
  final String name;
  final Widget child;

  /// Whether what is in [child] brings its own space around it.
  final bool inset;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: EdgeInsets.only(
          left: inset ? context.spacing.space2 : 0,
          top: inset ? 3 : 0,
        ),
        child: SizedBox(
          width: width,
          child: Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _styleOf(context, context.colors.contentSecondary),
          ),
        ),
      ),
      SizedBox(
        width: context.spacing.space3 - (inset ? context.spacing.space2 : 0),
      ),
      Expanded(child: child),
    ],
  );
}

/// A value of a word or two: what it was, and what it is.
class ValueChange extends StatelessWidget {
  const ValueChange(this.change, {required this.kind, this.name, super.key});

  final ToldChange change;
  final ReviewedKind kind;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final quiet = _styleOf(context, context.colors.contentSecondary);
    final loud = _styleOf(context, context.colors.contentPrimary);
    final (:before, :after) = (before: change.before, after: change.after);
    return Text.rich(
      TextSpan(
        children: [
          if (name case final name?) TextSpan(text: "$name  ", style: quiet),
          if (before != null)
            TextSpan(
              text: before,
              style: kind == ReviewedKind.removed
                  ? quiet
                  : quiet.copyWith(
                      decoration: TextDecoration.lineThrough,
                      decorationColor: context.colors.contentSecondary,
                    ),
            ),
          if (before != null && after != null)
            TextSpan(text: "  →  ", style: quiet),
          if (after != null) TextSpan(text: after, style: loud),
        ],
      ),
      semanticsLabel: [
        ?name,
        if (before != null) "was $before",
        if (after != null) "is $after",
      ].join(", "),
    );
  }
}

/// A longer text. One of which a part changed stands there once, with the words
/// that went and came marked in it. One that was written again stands beside
/// what it was.
class _TextChange extends StatelessWidget {
  const _TextChange(this.change, {required this.kind, required this.beside});

  final ToldChange change;
  final ReviewedKind kind;
  final bool beside;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (:before, :after) = (before: change.before, after: change.after);
    Widget whole(String text, Color color) => Text(
      text,
      maxLines: MarkedText._lines,
      overflow: TextOverflow.ellipsis,
      style: _styleOf(context, color),
    );
    if (before == null || after == null) {
      if (kind == ReviewedKind.changed) {
        return MarkedText([
          TextPiece(
            before == null ? TextChange.added : TextChange.removed,
            after ?? before ?? "",
          ),
        ]);
      }
      return whole(
        after ?? before ?? "",
        after == null ? colors.contentSecondary : colors.contentPrimary,
      );
    }
    if (before == after) {
      return whole("The order changed", colors.contentPrimary);
    }
    // Half a number means nothing, so only texts are compared by word.
    final pieces = switch ((
      change.difference.before?.authoredPayload,
      change.difference.after?.authoredPayload,
    )) {
      (
        skir.DataValue_stringValueWrapper(value: final old),
        skir.DataValue_stringValueWrapper(value: final now),
      ) =>
        textDifference(old, now),
      _ => const <TextPiece>[],
    };
    if (pieces.any((it) => it.change == TextChange.kept)) {
      return MarkedText(pieces);
    }
    final old = whole(before, colors.contentSecondary);
    final now = whole(after, colors.contentPrimary);
    final arrow = Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Icon(
        Icons.arrow_forward_rounded,
        size: 16,
        color: colors.contentSecondary,
      ),
    );
    if (!beside) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: context.spacing.space1,
        children: [
          old,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: context.spacing.space1,
            children: [
              arrow,
              Expanded(child: now),
            ],
          ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: context.spacing.space3,
      children: [
        Expanded(child: old),
        arrow,
        Expanded(child: now),
      ],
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
    final style = _styleOf(context, colors.contentPrimary);
    TextStyle marked(Color color, {bool gone = false}) => style.copyWith(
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
                TextChange.skipped => style.copyWith(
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
