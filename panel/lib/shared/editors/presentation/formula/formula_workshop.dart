import "package:typewriter_panel/typewriter_panel.dart";

/// The large editor of a formula, with its line numbers, what can be used in
/// it, and a search.
class FormulaWorkshop extends HookWidget {
  const FormulaWorkshop({
    required this.session,
    required this.title,
    this.wanted,
    this.findings = const [],
    super.key,
  });

  static const _size = Size(1000, 680);

  final FormulaSession session;

  /// What the formula is for.
  final String title;
  final String? wanted;
  final List<String> findings;

  @override
  Widget build(BuildContext context) {
    final field = useInputFieldController(
      inputDebugLabel: "Large formula",
      surroundingDebugLabel: "Surrounding large formula",
    );
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => field.requestInputFocus(),
      );
      return null;
    }, const []);
    final search = useMemoized(() => FormulaSearch(session), [session]);
    useEffect(() => search.dispose, [search]);
    useListenable(search);
    void close() => Navigator.of(context).pop();

    final phone = context.isMobile;
    final space = context.spacing;
    final editor = _Page(
      title: title,
      session: session,
      field: field,
      search: search,
      actions: [
        ActionShortcut(
          command: FieldCommands.findInFormula,
          priority: 1990,
          onInvoke: (_) => search.open(),
        ),
        ActionShortcut(
          command: FieldCommands.openFormula,
          label: "Back to the field",
          priority: 1990,
          show: false,
          onInvoke: (_) => close(),
        ),
      ],
    );
    final body = Surface(
      color: context.colors.surfaceRaised,
      child: Padding(
        padding: EdgeInsets.all(phone ? space.space3 : space.space4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Head(
              session: session,
              title: title,
              onFind: search.open,
              onClose: close,
            ),
            SizedBox(height: space.space3),
            if (search.isOpen)
              Padding(
                padding: EdgeInsets.only(bottom: space.space2),
                child: FormulaSearchBar(
                  search: search,
                  onClosed: field.requestInputFocus,
                ),
              ),
            Expanded(
              child: phone
                  ? editor
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: space.space4,
                      children: [
                        Expanded(child: editor),
                        SizedBox(
                          width: 260,
                          child: FormulaNames(
                            session: session,
                            onWritten: field.requestInputFocus,
                          ),
                        ),
                      ],
                    ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: space.space3,
              children: [
                Expanded(
                  child: FormulaStatus(
                    session: session,
                    wanted: wanted,
                    findings: findings,
                  ),
                ),
                if (!phone) _CaretPlace(session),
              ],
            ),
            FormulaFixes(session: session, onFixed: field.requestInputFocus),
            if (phone && session.canWrite) ...[
              SizedBox(height: space.space2),
              FormulaSigns(session: session),
            ],
          ],
        ),
      ),
    );
    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: NavigationCommands.dismiss,
          priority: 99,
          show: false,
          onInvoke: (_) => close(),
        ),
      ],
      child: Dialog(
        insetPadding: phone ? EdgeInsets.zero : EdgeInsets.all(space.space4),
        shape: phone ? const RoundedRectangleBorder() : null,
        child: phone
            ? body
            : ConstrainedBox(
                constraints: BoxConstraints.loose(_size),
                child: body,
              ),
      ),
    );
  }
}

class _Head extends HookWidget {
  const _Head({
    required this.session,
    required this.title,
    required this.onFind,
    required this.onClose,
  });

  final FormulaSession session;
  final String title;
  final VoidCallback onFind;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    useListenable(session);
    return Row(
      spacing: context.spacing.space1,
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        Button.icon(
          label: "Undo",
          icon: const Icon(Icons.undo_rounded),
          onPressed: session.canUndo ? session.undo : null,
        ),
        Button.icon(
          label: "Redo",
          icon: const Icon(Icons.redo_rounded),
          onPressed: session.canRedo ? session.redo : null,
        ),
        Button.icon(
          label: "Find",
          command: FieldCommands.findInFormula,
          icon: const Icon(Icons.search_rounded),
          onPressed: onFind,
        ),
        SizedBox(width: context.spacing.space1),
        Button(
          label: "Done",
          strength: ButtonStrength.solid,
          onPressed: onClose,
        ),
      ],
    );
  }
}

/// The text with its line numbers, in the well it lies in.
class _Page extends HookWidget {
  const _Page({
    required this.title,
    required this.session,
    required this.field,
    required this.search,
    required this.actions,
  });

  final String title;
  final FormulaSession session;
  final InputFieldController field;
  final FormulaSearch search;
  final List<ActionShortcut> actions;

  @override
  Widget build(BuildContext context) {
    useListenable(session);
    useListenable(field.inputFocusNode);
    final colors = WellColors.of(context);
    final style = Theme.of(context).textTheme.bodyMedium!.technical
        .copyWith(height: 1.6, fontSize: 14);
    final lines = "\n".allMatches(session.text.text).length + 1;
    final digit = useMemoized(() {
      final painter = TextPainter(
        text: TextSpan(text: "0", style: style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }, [style, MediaQuery.textScalerOf(context)]);
    final gutter = 26 + digit * max(2, "$lines".length);
    return Well(
      open: field.inputFocusNode.hasFocus,
      reacts: false,
      cursor: SystemMouseCursors.text,
      child: FormulaGround(
        color: colors.fill,
        child: LayoutBuilder(
          builder: (context, room) => SingleChildScrollView(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: () {
                session.text.selection = TextSelection.collapsed(
                  offset: session.text.text.length,
                );
                field.requestInputFocus();
              },
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: room.maxHeight),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: _LineNumbers(
                    session: session,
                    focus: field.inputFocusNode,
                    style: style,
                    width: gutter,
                    child: FormulaEditorField(
                      session: session,
                      field: field,
                      semanticLabel: title,
                      actions: actions,
                      found: search.found,
                      current: search.current,
                      look: FieldLook(
                        hint: "Write a formula",
                        shape: FieldShape(
                          bare: true,
                          text: style,
                          padding: EdgeInsets.fromLTRB(gutter, 10, 14, 10),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws the number of every line of the text of [focus] in the [width] before
/// it. A line that wraps has one.
class _LineNumbers extends StatelessWidget {
  const _LineNumbers({
    required this.session,
    required this.focus,
    required this.style,
    required this.width,
    required this.child,
  });

  final FormulaSession session;
  final FocusNode focus;
  final TextStyle style;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    foregroundPainter: _LineNumbersPainter(
      session: session,
      focus: focus,
      style: style.copyWith(color: context.colors.contentHelper),
      lit: context.colors.contentPrimary,
      width: width,
      scaler: MediaQuery.textScalerOf(context),
      owner: context,
    ),
    child: child,
  );
}

class _LineNumbersPainter extends CustomPainter {
  _LineNumbersPainter({
    required this.session,
    required this.focus,
    required this.style,
    required this.lit,
    required this.width,
    required this.scaler,
    required this.owner,
  }) : super(repaint: Listenable.merge([session, focus]));

  final FormulaSession session;
  final FocusNode focus;
  final TextStyle style;

  /// The number of the line the caret is on.
  final Color lit;
  final double width;
  final TextScaler scaler;
  final BuildContext owner;

  @override
  void paint(Canvas canvas, Size size) {
    final editable = editableOf(focus);
    final own = owner.findRenderObject();
    if (editable == null || own is! RenderBox) return;
    final to = editable.getTransformTo(own);
    final text = session.text.text;
    final caret = session.text.selection.extentOffset;
    var start = 0;
    for (final (index, line) in text.split("\n").indexed) {
      final end = start + line.length;
      final here = start <= caret && caret <= end;
      final painter = TextPainter(
        text: TextSpan(
          text: "${index + 1}",
          style: here ? style.copyWith(color: lit) : style,
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final at = MatrixUtils.transformRect(
        to,
        editable.getLocalRectForCaret(TextPosition(offset: start)),
      );
      painter
        ..paint(
          canvas,
          Offset(width - 14 - painter.width, at.center.dy - painter.height / 2),
        )
        ..dispose();
      start = end + 1;
    }
  }

  @override
  bool shouldRepaint(_LineNumbersPainter old) =>
      old.session != session ||
      old.style != style ||
      old.lit != lit ||
      old.width != width ||
      old.scaler != scaler;
}

class _CaretPlace extends HookWidget {
  const _CaretPlace(this.session);

  final FormulaSession session;

  @override
  Widget build(BuildContext context) {
    useListenable(session);
    final selection = session.text.selection;
    if (!selection.isValid) return const SizedBox.shrink();
    final before = session.text.text.substring(0, selection.extentOffset);
    final line = "\n".allMatches(before).length + 1;
    final column = before.length - before.lastIndexOf("\n");
    final chosen = selection.end - selection.start;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        chosen == 0
            ? "Line $line, column $column"
            : chosen == 1
            ? "1 character selected"
            : "$chosen characters selected",
        style: helperTextStyleOf(context).resolve({}),
      ),
    );
  }
}
