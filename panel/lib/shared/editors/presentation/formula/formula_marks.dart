import "package:typewriter_panel/typewriter_panel.dart";

/// Marks parts of the text of a formula: a bracket with its other half, every
/// use of the name at the caret, and what a person searches for.
///
/// The marks are drawn over the text and let it through, since the field below
/// owns the text and everything about its layout.
class FormulaMarks extends HookWidget {
  const FormulaMarks({
    required this.session,
    required this.focus,
    required this.child,
    this.found = const [],
    this.current,
    super.key,
  });

  final FormulaSession session;
  final FocusNode focus;

  /// What a person searches for.
  final List<TextRange> found;

  /// The one of [found] the person is at.
  final int? current;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _MarksPainter(
      session: session,
      focus: focus,
      inks: FormulaInks.of(context, background: FormulaGround.maybeOf(context)),
      found: found,
      current: current,
      owner: context,
    ),
    child: child,
  );
}

class _MarksPainter extends CustomPainter {
  _MarksPainter({
    required this.session,
    required this.focus,
    required this.inks,
    required this.found,
    required this.current,
    required this.owner,
  }) : super(repaint: Listenable.merge([session, focus]));

  final FormulaSession session;
  final FocusNode focus;
  final FormulaInks inks;
  final List<TextRange> found;
  final int? current;
  final BuildContext owner;

  @override
  void paint(Canvas canvas, Size size) {
    final editable = editableOf(focus);
    final own = owner.findRenderObject();
    if (editable == null || own is! RenderBox) return;
    final to = editable.getTransformTo(own);
    void mark(TextRange range, Color color) {
      if (range.end > session.text.text.length) return;
      final paint = Paint()..color = color;
      final boxes = editable.getBoxesForSelection(
        TextSelection(baseOffset: range.start, extentOffset: range.end),
      );
      for (final box in boxes) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            MatrixUtils.transformRect(to, box.toRect()).inflate(1),
            const Radius.circular(5),
          ),
          paint,
        );
      }
    }

    for (final (index, range) in found.indexed) {
      mark(
        range,
        index == current
            ? inks.found
            : inks.found.withValues(alpha: inks.found.a / 2),
      );
    }
    final selection = session.text.selection;
    if (!focus.hasFocus || !selection.isValid || !selection.isCollapsed) return;
    final reading = session.reading;
    final caret = selection.extentOffset;
    if (reading.pairAt(caret) case final pair?) {
      mark(pair.open, inks.mark);
      mark(pair.close, inks.mark);
      return;
    }
    final same = reading.sameAs(caret);
    if (same.length < 2) return;
    for (final range in same) {
      mark(range, inks.mark);
    }
  }

  @override
  bool shouldRepaint(_MarksPainter old) =>
      old.session != session ||
      old.inks != inks ||
      old.current != current ||
      !listEquals(old.found, found);
}

/// The text of the field that [focus] belongs to, or null before it is laid
/// out.
RenderEditable? editableOf(FocusNode focus) {
  final editable = focus.context
      ?.findAncestorStateOfType<EditableTextState>()
      ?.renderEditable;
  return editable != null && editable.attached ? editable : null;
}
