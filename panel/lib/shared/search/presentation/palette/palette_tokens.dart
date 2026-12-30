import "package:typewriter_panel/typewriter_panel.dart";

/// Below this width of the query box the icon alone says which filter it is.
const _roomForNames = 480.0;

/// Holds the text of the query field and draws it: a chip for every finished
/// filter, and operators, brackets and names of filters apart from words.
class PaletteFieldController extends TextEditingController {
  PaletteFieldController(this._session);

  final PaletteSession _session;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    required bool withComposing,
    TextStyle? style,
  }) {
    final query = _session.shownQuery;
    if (query == null || query.field != text) {
      return super.buildTextSpan(
        context: context,
        withComposing: withComposing,
        style: style,
      );
    }
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    final plain = style ?? DefaultTextStyle.of(context).style;
    final sign = plain.copyWith(
      color: context.colors.contentInfo,
      fontVariations: const [FontVariation.weight(600)],
    );
    final spans = <InlineSpan>[];
    void write(int start, int end, [TextStyle? style]) {
      final cuts = {
        start,
        for (final cut in [composing.start, composing.end])
          if (cut > start && cut < end) cut,
        end,
      }.toList();
      for (var index = 0; index < cuts.length - 1; index++) {
        final typing =
            cuts[index] >= composing.start && cuts[index + 1] <= composing.end;
        spans.add(
          TextSpan(
            text: text.substring(cuts[index], cuts[index + 1]),
            style: typing
                ? (style ?? plain).copyWith(
                    decoration: TextDecoration.underline,
                  )
                : style,
          ),
        );
      }
    }

    var at = 0;
    for (final piece in query.reading.pieces) {
      write(at, piece.start);
      at = piece.end;
      if (query.marks[text[piece.start]] case final filter?) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: PaletteFilterToken(
              filter: filter,
              isLeftOut: piece.isNegated,
              text: style,
              onTurn: () => _session.turnFilter(piece.start),
              onRemove: () => _session.removeFilter(piece.start),
            ),
          ),
        );
      } else if (piece.filter?.definition.key.length case final name?) {
        write(piece.start, piece.start + name, sign);
        write(piece.start + name, piece.end);
      } else {
        write(piece.start, piece.end, sign);
      }
    }
    write(at, text.length);
    return TextSpan(style: style, children: spans);
  }
}

/// Tells the filters in the field whether there is room for their names.
class PaletteFieldRoom extends InheritedWidget {
  const PaletteFieldRoom({
    required double width,
    required super.child,
    super.key,
  }) : _named = width >= _roomForNames;

  final bool _named;

  static bool _namesFit(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaletteFieldRoom>()?._named ??
      true;

  @override
  bool updateShouldNotify(PaletteFieldRoom oldWidget) =>
      oldWidget._named != _named;
}

/// A finished filter in the query. Pressing it leaves out what it finds, or
/// stops leaving it out.
///
/// It is as tall as the text around it, so the field never grows.
class PaletteFilterToken extends StatelessWidget {
  const PaletteFilterToken({
    required this.filter,
    required this.onTurn,
    required this.onRemove,
    required this.text,
    this.isLeftOut = false,
    super.key,
  });

  final SearchFilter filter;
  final VoidCallback onTurn;
  final VoidCallback onRemove;

  /// Whether the query leaves out what the filter finds.
  final bool isLeftOut;

  /// How the words of the query look.
  final TextStyle? text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final SearchFilter(:definition, :value) = filter;
    final color = isLeftOut ? colors.contentDanger : colors.contentInfo;
    final name = "${definition.label}: ${value.text}";
    final height = MediaQuery.textScalerOf(context)
        .scale((text?.fontSize ?? 14) * (text?.height ?? 1.4));
    return TextFieldTapRegion(
      child: ExcludeFocus(
        child: Container(
          height: height,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Pressable(
                label: isLeftOut ? "Stop leaving out $name" : "Leave out $name",
                tooltip: isLeftOut ? "Stop leaving out" : "Leave out",
                radius: 6,
                onPressed: onTurn,
                child: Padding(
                  padding: const EdgeInsets.only(left: 5, right: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 5,
                    children: [
                      Icones.value(
                        definition.shownIcon,
                        size: 15,
                        color: color,
                      ),
                      if (PaletteFieldRoom._namesFit(context))
                        Text(
                          "${definition.label}:",
                          style: text?.copyWith(
                            color: color,
                            fontVariations: const [FontVariation.weight(600)],
                          ),
                        ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 200),
                        child: Text(
                          value.text,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text?.copyWith(
                            color: colors.contentPrimary,
                            decoration: isLeftOut
                                ? TextDecoration.lineThrough
                                : null,
                            decorationColor: color,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Pressable(
                label: "Remove $name",
                tooltip: "Remove filter",
                command: SearchCommands.removeFilter,
                radius: 6,
                color: colors.contentSecondary,
                onPressed: onRemove,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.spacing.space1,
                  ),
                  child: const Icon(Icons.close_rounded, size: 14),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stands behind the text of the query field, in the place of what still has to
/// be typed: the letters that complete a name, or what is missing.
///
/// It is laid over the field, whose text starts at [inset]. A text that fills
/// the field leaves no room for it.
class PaletteTypingHint extends StatelessWidget {
  const PaletteTypingHint({
    required this.field,
    required this.style,
    required this.inset,
    required this.child,
    super.key,
  });

  final PaletteFieldController field;
  final TextStyle? style;
  final double inset;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.merge(this.style);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: CustomMultiChildLayout(
        delegate: _BehindText(),
        children: [
          LayoutId(
            id: _HintPart.typed,
            // Only its width counts. The field shows the same.
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0,
                  child: Text.rich(
                    field.buildTextSpan(
                      context: context,
                      withComposing: false,
                      style: style,
                    ),
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ),
          ),
          LayoutId(id: _HintPart.hint, child: child),
        ],
      ),
    );
  }
}

enum _HintPart { typed, hint }

class _BehindText extends MultiChildLayoutDelegate {
  /// Less than this holds no word.
  static const _least = 48.0;

  @override
  void performLayout(Size size) {
    final typed = layoutChild(
      _HintPart.typed,
      BoxConstraints(maxHeight: size.height),
    );
    positionChild(_HintPart.typed, Offset(0, (size.height - typed.height) / 2));
    final room = size.width - typed.width;
    final hint = layoutChild(
      _HintPart.hint,
      room < _least
          ? BoxConstraints.tight(Size.zero)
          : BoxConstraints(maxWidth: room, maxHeight: size.height),
    );
    positionChild(
      _HintPart.hint,
      Offset(typed.width, (size.height - hint.height) / 2),
    );
  }

  @override
  bool shouldRelayout(_BehindText oldDelegate) => false;
}

/// What the query still waits for, quieter than what is typed.
class PaletteMissing extends StatelessWidget {
  const PaletteMissing({required this.text, required this.style, super.key});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.only(left: 5),
        child: Text(
          text,
          style: style?.copyWith(
            color: context.colors.contentSecondary.withValues(alpha: 0.75),
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ),
  );
}

/// The letters that are [missing] of a name, with the key that adds them.
///
/// Pressing the key does the same as the real one, and the field keeps the
/// keyboard.
class PaletteCompletionHint extends StatelessWidget {
  const PaletteCompletionHint({
    required this.missing,
    required this.style,
    required this.label,
    required this.onComplete,
    super.key,
  });

  final String missing;
  final TextStyle? style;

  /// What completing it does.
  final String label;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: context.spacing.space2,
    children: [
      Flexible(
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: Text(
              missing,
              style: style?.copyWith(
                color: context.colors.contentSecondary.withValues(alpha: 0.75),
              ),
              maxLines: 1,
              overflow: TextOverflow.clip,
              softWrap: false,
            ),
          ),
        ),
      ),
      // Part of the field, so a click on it is not one outside.
      TextFieldTapRegion(
        child: ExcludeFocus(
          child: Pressable(
            label: label,
            tooltip: label,
            radius: 6,
            onPressed: onComplete,
            child: const CommandKeysDisplay(
              SearchCommands.completeFilter,
              size: 11,
            ),
          ),
        ),
      ),
    ],
  );
}
