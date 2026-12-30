import "package:typewriter_panel/typewriter_panel.dart";

/// The text of a formula with everything that helps to write it: its colors,
/// suggestions, explanations, brackets and undo.
///
/// The field of the inspector and the large editor are both this one. They
/// differ in what stands around it and in what Enter and Tab do.
class FormulaEditorField extends HookWidget {
  const FormulaEditorField({
    required this.session,
    required this.field,
    required this.semanticLabel,
    this.look = const FieldLook(),
    this.actions = const [],
    this.always = const [],
    this.states,
    this.enabled = true,
    this.onFinish,
    this.mostLines,
    this.found = const [],
    this.current,
    super.key,
  });

  final FormulaSession session;
  final InputFieldController field;

  /// The name assistive technology reads for the text.
  final String semanticLabel;
  final FieldLook look;

  /// What else the keyboard does while a person writes here.
  final List<ActionShortcut> actions;

  /// What it does as well while a person only stands on the field.
  final List<ActionShortcut> always;
  final WidgetStatesController? states;
  final bool enabled;

  /// Called when Enter ends a formula of one whole line. Without it, Enter
  /// always starts a new line and Tab moves lines.
  final VoidCallback? onFinish;

  /// How many lines it grows to before it scrolls, or null to keep growing.
  final int? mostLines;

  /// What a person searches for, and the one of these they are at.
  final List<TextRange> found;
  final int? current;

  @override
  Widget build(BuildContext context) {
    final focus = field.inputFocusNode;
    final suggestions = useMemoized(
      () => FormulaSuggestions(session: session, focus: focus),
      [session, focus],
    );
    useEffect(() => suggestions.dispose, [suggestions]);
    final pointing = useMemoized(
      () => FormulaPointing(session: session, focus: focus),
      [session, focus],
    );
    useEffect(() => pointing.dispose, [pointing]);
    useListenable(session);
    useListenable(suggestions);
    useListenable(pointing);
    useListenable(focus);
    useFocusedChange(focus, ({required hasFocus}) {
      if (hasFocus) session.attend();
    }, [session]);

    useEffect(() {
      if (session.jumps == 0) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final state = focus.context
            ?.findAncestorStateOfType<EditableTextState>();
        if (state == null || !state.mounted || !focus.hasFocus) return;
        state.bringIntoView(session.text.selection.extent);
      });
      return null;
    }, [session.jumps]);

    final writing = suggestions.isOpen || pointing.hint != null;
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => session.helpWith(isOpen: writing),
      );
      return null;
    }, [writing]);

    final typing = useMemoized(() => _Typing(session), [session]);
    final helps = FormulaPopup.helps(suggestions, pointing);
    final finishes =
        onFinish != null && session.typing.isFinishedBy(session.text.value);

    return _UndoesFormula(
      session: session,
      child: _Anchored(
        focus: focus,
        at: helps ? FormulaPopup.placeOf(suggestions, pointing) : null,
        source: session.text.text,
        popup: FormulaPopup(suggestions: suggestions, pointing: pointing),
        child: MouseRegion(
          onHover: (event) => pointing.hover(_offsetAt(focus, event.position)),
          onExit: (_) => pointing.hover(null),
          child: FormulaMarks(
            session: session,
            focus: focus,
            found: found,
            current: current,
            child: EditorTextField(
              controller: session.text,
              inputFieldController: field,
              statesController: states,
              enabled: enabled,
              readOnly: !session.canWrite,
              semanticLabel: semanticLabel,
              look: look.copyWith(
                shape: look.shape.copyWith(
                  text: Theme.of(context).textTheme.bodyMedium!
                      .merge(look.shape.text)
                      .technical,
                ),
              ),
              entry: TextEntry(
                minLines: 1,
                maxLines: mostLines,
                suggestions: false,
                formatters: [typing],
              ),
              keys: FieldKeys(
                always: always,
                typing: [
                  ..._suggestionActions(suggestions),
                  ..._pointingActions(pointing, open: !suggestions.isOpen),
                  ..._editingActions(
                    session,
                    onFinish: finishes ? onFinish : null,
                    movesLines: onFinish == null,
                  ),
                  ...actions,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The place in the text below [global], or null beside the text.
  static int? _offsetAt(FocusNode focus, Offset global) {
    final editable = editableOf(focus);
    if (editable == null) return null;
    final offset = editable.getPositionForPoint(global).offset;
    final local = editable.globalToLocal(global);
    // Only the letters around the place count, so a long formula is not
    // measured again for every move of the mouse.
    final near = TextSelection(
      baseOffset: max(0, offset - 1),
      extentOffset: min(editable.plainText.length, offset + 1),
    );
    for (final box in editable.getBoxesForSelection(near)) {
      if (!box.toRect().contains(local)) continue;
      final before = editable.getLocalRectForCaret(
        TextPosition(offset: offset),
      );
      return local.dx < before.left ? max(0, offset - 1) : offset;
    }
    return null;
  }
}

/// Helps with what a person types. What a command writes is left as it is.
class _Typing extends TextInputFormatter {
  _Typing(this.session);

  final FormulaSession session;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) =>
      newValue.composing.isValid && !newValue.composing.isCollapsed ||
          oldValue.composing.isValid && !oldValue.composing.isCollapsed
      ? newValue
      : session.typing.helped(oldValue, newValue);
}

/// Lets the keys and menus for undo go through the history of [session].
class _UndoesFormula extends StatelessWidget {
  const _UndoesFormula({required this.session, required this.child});

  final FormulaSession session;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      UndoTextIntent: CallbackAction<UndoTextIntent>(
        onInvoke: (_) => session.undo(),
      ),
      RedoTextIntent: CallbackAction<RedoTextIntent>(
        onInvoke: (_) => session.redo(),
      ),
    },
    child: child,
  );
}

/// Shows [popup] below the letter at [at] of the text in [child].
class _Anchored extends HookWidget {
  const _Anchored({
    required this.focus,
    required this.at,
    required this.source,
    required this.popup,
    required this.child,
  });

  final FocusNode focus;

  /// Null while there is nothing to show.
  final int? at;
  final String source;
  final Widget popup;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final place = useState<Rect?>(null);
    final at = this.at;
    useEffect(() {
      if (at == null) return null;
      // The text is laid out after this build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        final own = context.findRenderObject();
        final editable = editableOf(focus);
        if (editable == null || own is! RenderBox) return;
        place.value = MatrixUtils.transformRect(
          editable.getTransformTo(own),
          editable.getLocalRectForCaret(
            TextPosition(offset: min(at, editable.plainText.length)),
          ),
        );
      });
      return null;
    }, [at, source]);
    final rect = place.value;
    return Stack(
      fit: StackFit.passthrough,
      // The focus ring lies outside the field.
      clipBehavior: Clip.none,
      children: [
        child,
        Positioned.fromRect(
          rect: rect ?? Rect.zero,
          // Assistive technology reaches the popup through this place. Merged
          // with something beside it that opens an overlay too, such as a
          // tooltip, one of the two would be lost.
          child: Semantics(
            container: true,
            child: AnchoredOverlayPortal(
              visible: at != null && rect != null,
              config: AnchoredOverlayConfig(
                sharedAxisConstraintMode: SharedAxisConstraintMode.none,
                maxWidth: FormulaPopup.width,
                maxHeight: 420,
                // Clear of the focus ring of a field of one line.
                spacing: context.spacing.space3,
              ),
              overlayBuilder: (context, _) => popup,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ],
    );
  }
}

List<ActionShortcut> _suggestionActions(FormulaSuggestions suggestions) => [
  ActionShortcut(
    command: FieldCommands.suggestFormula,
    priority: 1997,
    onInvoke: (_) => suggestions.ask(),
  ),
  if (suggestions.highlighted != null) ...[
    ActionShortcut(
      command: SearchCommands.useResult,
      label: "Accept suggestion",
      priority: 2000,
      onInvoke: (_) => suggestions.acceptHighlighted(),
    ),
    ActionShortcut(
      command: NavigationCommands.next,
      show: false,
      priority: 1999,
      onInvoke: (_) => suggestions.acceptHighlighted(),
    ),
  ],
  if (suggestions.isOpen) ...[
    ActionShortcut.direction(
      command: SearchCommands.highlightResult,
      label: "Switch suggestions",
      priority: 1999,
      onDirection: (_, direction) => switch (direction) {
        TraversalDirection.up => suggestions.move(-1),
        TraversalDirection.down => suggestions.move(1),
        _ => null,
      },
    ),
    ActionShortcut(
      command: NavigationCommands.dismiss,
      label: "Dismiss suggestions",
      priority: 1998,
      onInvoke: (_) => suggestions.close(),
    ),
  ],
];

List<ActionShortcut> _pointingActions(
  FormulaPointing pointing, {
  required bool open,
}) => [
  ActionShortcut(
    command: FieldCommands.explainFormula,
    priority: 1996,
    onInvoke: (_) => pointing.explainCaret(),
  ),
  if (open && pointing.remark != null)
    ActionShortcut(
      command: NavigationCommands.dismiss,
      label: "Dismiss explanation",
      priority: 1997,
      onInvoke: (_) => pointing.hide(),
    )
  else if (open && pointing.hint != null)
    ActionShortcut(
      command: NavigationCommands.dismiss,
      label: "Dismiss help",
      priority: 1997,
      onInvoke: (_) => pointing.closeHint(),
    ),
];

List<ActionShortcut> _editingActions(
  FormulaSession session, {
  required VoidCallback? onFinish,
  required bool movesLines,
}) {
  void edit(TextEditingValue Function(TextEditingValue value) change) =>
      session.put(change(session.text.value));
  return [
    if (session.canWrite) ...[
      if ((session.advice.isEmpty ? session.notes : session.advice)
              .firstWhereOrNull((it) => it.fix != null)
              ?.fix
          case final fix?)
        ActionShortcut(
          command: FieldCommands.fixFormula,
          label: fix.does,
          priority: 1995,
          onInvoke: (_) => session.take(fix),
        ),
      ActionShortcut(
        command: FieldCommands.commentFormula,
        show: false,
        priority: 1990,
        onInvoke: (_) => edit(session.typing.commented),
      ),
      if (session.hasPlaces)
        ActionShortcut(
          command: NavigationCommands.next,
          label: "Next part",
          priority: 1990,
          onInvoke: (_) => session.goToNextPlace(),
        )
      else if (movesLines)
        ActionShortcut(
          command: NavigationCommands.next,
          show: false,
          priority: 1989,
          onInvoke: (_) =>
              edit((value) => session.typing.indented(value, back: false)),
        ),
      if (movesLines)
        ActionShortcut(
          command: NavigationCommands.previous,
          show: false,
          priority: 1989,
          onInvoke: (_) =>
              edit((value) => session.typing.indented(value, back: true)),
        ),
    ],
    ActionShortcut(
      command: FieldCommands.widenSelection,
      show: false,
      priority: 1990,
      onInvoke: (_) => session.text.selection = session.typing.widened(
        session.reading,
        session.text.selection,
      ),
    ),
    if (onFinish != null)
      ActionShortcut(
        command: SearchCommands.useResult,
        label: "Finish",
        priority: 1000,
        onInvoke: (_) => onFinish(),
      ),
  ];
}
