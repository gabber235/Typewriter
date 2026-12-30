import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// The name assistive technology reads for the open list of completions.
const formulaCompletionsSemanticLabel = "Formula completions";

/// Completes the text input below it as a formula, unless [complete] is null,
/// and lets it say what it means where [explain] does and offer the fixes that
/// [fix] finds for what is wrong with it.
class FormulaCompletionScope extends InheritedWidget {
  const FormulaCompletionScope({
    required this.complete,
    required super.child,
    this.explain,
    this.fix,
    super.key,
  });

  final FormulaCompleter? complete;
  final FormulaExplainer? explain;
  final FormulaFixer? fix;

  static FormulaCompletionScope? _maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FormulaCompletionScope>();

  @override
  bool updateShouldNotify(FormulaCompletionScope oldWidget) =>
      oldWidget.complete != complete ||
      oldWidget.explain != explain ||
      oldWidget.fix != fix;
}

/// What a text field takes on to be completed as a formula.
final class FormulaCompletionBinding {
  const FormulaCompletionBinding._({
    required this.controller,
    required this.inputFieldController,
    required this.actions,
    required this.typed,
  });

  final TextEditingController controller;
  final InputFieldController inputFieldController;

  /// The keys that work while the field has focus.
  final List<ActionShortcut> actions;

  /// To call after every change the user makes to the text.
  final VoidCallback typed;
}

/// The field [builder] makes, with a list below it of what can be written at
/// the caret where a [FormulaCompletionScope] completes it.
///
/// The list opens while a name is typed or on Control and Space. The arrow
/// keys and Tab move through it, Enter writes the highlighted entry and
/// Escape closes it. The field keeps the focus all along. Nothing is
/// highlighted once the caret's word is one of the entries, so Enter and Tab
/// then leave the field as they always do.
///
/// Where the scope explains the formula, what is wrong is underlined, and
/// Control and I or a resting mouse tells what stands at a place. A button below
/// the field takes away what can be fixed.
class FormulaCompletionField extends StatelessWidget {
  const FormulaCompletionField({
    required this.text,
    required this.builder,
    super.key,
  });

  /// The text the field first holds.
  final String text;

  /// Builds the field; it gets null where nothing completes it.
  final Widget Function(FormulaCompletionBinding? completion) builder;

  @override
  Widget build(BuildContext context) =>
      switch (FormulaCompletionScope._maybeOf(context)) {
        FormulaCompletionScope(:final complete?, :final explain, :final fix) =>
          _CompletedField(
            complete: complete,
            explain: explain,
            fix: fix,
            text: text,
            builder: builder,
          ),
        _ => builder(null),
      };
}

class _CompletedField extends HookWidget {
  const _CompletedField({
    required this.complete,
    required this.explain,
    required this.fix,
    required this.text,
    required this.builder,
  });

  final FormulaCompleter complete;
  final FormulaExplainer? explain;
  final FormulaFixer? fix;
  final String text;
  final Widget Function(FormulaCompletionBinding? completion) builder;

  @override
  Widget build(BuildContext context) {
    final controller = useMemoized(() => FormulaTextController(text: text));
    useEffect(() => controller.dispose, [controller]);
    final field = useInputFieldController(
      inputDebugLabel: "Formula",
      surroundingDebugLabel: "Surrounding formula",
    );
    final session = useMemoized(
      () => _CompletionSession(
        text: controller,
        focus: field.inputFocusNode,
        complete: complete,
      ),
      [controller, field],
    )..complete = complete;
    useEffect(() => session.dispose, [session]);
    useListenable(session);
    final explanations = useMemoized(
      () => FormulaExplanations(
        text: controller,
        focus: field.inputFocusNode,
        explain: explain,
      ),
      [controller, field],
    )..explain = explain;
    useEffect(() => explanations.dispose, [explanations]);
    useListenable(explanations);
    final offered = session.offered;
    // The list of completions needs the room more.
    final explained = offered.isEmpty ? explanations.shown : null;
    final highlighted = session.highlighted;
    final actions = useMemoized(
      () => [
        ..._completionActions(
          session,
          open: offered.isNotEmpty,
          highlights: highlighted != null,
        ),
        if (explain != null)
          ..._explanationActions(explanations, open: explained != null),
      ],
      [
        session,
        explanations,
        offered.isNotEmpty,
        highlighted != null,
        explain != null,
        explained != null,
      ],
    );
    // One portal shows both. Of two around the same field, assistive technology
    // reaches only what the outer one shows: their semantics merge into one
    // node, which keeps a single link to an overlay.
    final formula = AnchoredOverlayPortal(
      visible: offered.isNotEmpty || explained != null,
      config: AnchoredOverlayConfig(maxHeight: explained == null ? 240 : 160),
      overlayBuilder: (context, _) => explained == null
          ? _CompletionList(
              offered: offered,
              highlighted: highlighted,
              onHighlight: session.highlight,
              onChosen: session.accept,
            )
          : FormulaExplanationOverlay(explained),
      child: MouseRegion(
        onHover: (event) => explanations.hover(event.position),
        onExit: (_) => explanations.hover(null),
        child: builder(
          FormulaCompletionBinding._(
            controller: controller,
            inputFieldController: field,
            actions: actions,
            typed: session.typed,
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        formula,
        if ((fix, explanations.fixable) case (final fix?, final explanation?))
          FormulaFixes(
            source: controller.text,
            explanation: explanation,
            fix: fix,
            onFixed: () {
              explanations.refresh();
              field.inputFocusNode.requestFocus();
            },
          ),
        for (final note in explanations.notes)
          Padding(
            padding: EdgeInsets.only(top: context.spacing.space1),
            child: FormulaFixButton(
              label: "Use ${note.other}",
              detail: note.message,
              onPressed: () => explanations.take(note),
            ),
          ),
      ],
    );
  }
}

List<ActionShortcut> _completionActions(
  _CompletionSession session, {
  required bool open,
  required bool highlights,
}) {
  return [
    ActionShortcut(
      command: FieldCommands.suggestFormula,
      priority: 1997,
      onInvoke: (_) => session.ask(),
    ),
    if (highlights) ...[
      ActionShortcut(
        command: FieldCommands.useResult,
        label: "Accept suggestion",
        priority: 2000,
        onInvoke: (_) => session.acceptHighlighted(),
      ),
      for (final (command, delta) in const [
        (NavigationCommands.next, 1),
        (NavigationCommands.previous, -1),
      ])
        ActionShortcut(
          command: command,
          show: false,
          priority: 1999,
          onInvoke: (_) => session.move(delta),
        ),
    ],
    if (open) ...[
      ActionShortcut.direction(
        command: FieldCommands.highlightResult,
        label: "Switch suggestions",
        priority: 1999,
        onDirection: (_, direction) => switch (direction) {
          TraversalDirection.up => session.move(-1),
          TraversalDirection.down => session.move(1),
          _ => null,
        },
      ),
      ActionShortcut(
        command: NavigationCommands.dismiss,
        label: "Dismiss suggestions",
        priority: 1998,
        onInvoke: (_) => session.close(),
      ),
    ],
  ];
}

List<ActionShortcut> _explanationActions(
  FormulaExplanations explanations, {
  required bool open,
}) => [
  ActionShortcut(
    command: FieldCommands.explainFormula,
    priority: 1996,
    onInvoke: (_) => explanations.explainCaret(),
  ),
  if (open)
    ActionShortcut(
      command: NavigationCommands.dismiss,
      label: "Dismiss explanation",
      priority: 1998,
      onInvoke: (_) => explanations.hide(),
    ),
];

/// The completions of one field, from asking for them to writing one.
final class _CompletionSession extends ChangeNotifier {
  _CompletionSession({
    required this.text,
    required this.focus,
    required this.complete,
  }) {
    text.addListener(_textChanged);
    focus.addListener(_focusChanged);
  }

  /// How long typing has to pause before the next question.
  static const _quietPeriod = Duration(milliseconds: 120);

  static final _nameCharacter = RegExp(r"[\p{L}\p{N}_.]$", unicode: true);

  final TextEditingController text;
  final FocusNode focus;
  FormulaCompleter complete;

  Timer? _pause;

  /// Identifies the latest question; the answer to any other is dropped.
  var _turn = 0;
  _Answer? _answer;

  /// The entry the user moved to; null until they moved.
  int? _moved;
  var _disposed = false;

  /// What can be written where the caret is now.
  List<skir.FormulaCompletion> get offered =>
      _answer?.offeredIn(text.value) ?? const [];

  /// The entry that Enter writes, or null when the caret's word already is
  /// one of the entries and the user did not move to another.
  int? get highlighted {
    final offered = this.offered;
    if (offered.isEmpty) return null;
    if (_moved case final at?) return at.clamp(0, offered.length - 1);
    return offered.any((entry) => entry.isWrittenIn(text.text)) ? null : 0;
  }

  void typed() {
    _moved = null;
    final TextEditingValue(:selection, text: source) = text.value;
    final opens =
        selection.isValid &&
        selection.isCollapsed &&
        _nameCharacter.hasMatch(source.substring(0, selection.extentOffset));
    if (!opens) return close();
    _ask(after: _quietPeriod);
    notifyListeners();
  }

  void ask() => _ask(after: Duration.zero);

  void _ask({required Duration after}) {
    final turn = ++_turn;
    _pause?.cancel();
    _pause = Timer(after, () => unawaited(_read(turn)));
  }

  Future<void> _read(int turn) async {
    final asked = text.value;
    if (!asked.selection.isValid) return;
    List<skir.FormulaCompletion> entries;
    try {
      entries = await complete(asked.text, asked.selection.extentOffset);
    } on Object {
      // Completion only helps to write; the formula is checked without it.
      entries = const [];
    }
    if (turn != _turn) return;
    final finished =
        entries.length == 1 && entries.single.isWrittenIn(asked.text);
    _answer = _Answer(asked, finished ? const [] : entries);
    notifyListeners();
  }

  void highlight(int index) {
    if (_moved == index) return;
    _moved = index;
    notifyListeners();
  }

  void move(int step) {
    final count = offered.length;
    if (count == 0) return;
    final from = highlighted ?? (step > 0 ? -1 : 0);
    highlight((from + step) % count);
  }

  void acceptHighlighted() {
    if (highlighted case final index?) accept(offered[index]);
  }

  /// Writes [entry] as if the user typed it, so it is saved and undone like
  /// any other typing.
  void accept(skir.FormulaCompletion entry) {
    final field = focus.context;
    if (field == null || !offered.contains(entry)) return;
    final skir.FormulaTextSpan(:start, :end) = entry.replace;
    Actions.invoke(
      field,
      ReplaceTextIntent(
        text.value.copyWith(selection: TextSelection.collapsed(offset: end)),
        entry.insert,
        TextRange(start: start, end: end),
        SelectionChangedCause.keyboard,
      ),
    );
    close();
  }

  void close() {
    _turn++;
    _pause?.cancel();
    _moved = null;
    if (_answer == null) return;
    _answer = null;
    notifyListeners();
  }

  void _textChanged() {
    if (_answer == null) return;
    final building =
        SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks;
    if (!building) return notifyListeners();
    // The field takes on a text someone else changed while it builds.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) notifyListeners();
    });
  }

  void _focusChanged() {
    if (!focus.hasFocus) close();
  }

  @override
  void dispose() {
    _disposed = true;
    _turn++;
    _pause?.cancel();
    text.removeListener(_textChanged);
    focus.removeListener(_focusChanged);
    super.dispose();
  }
}

/// The [entries] that can be written in the text and at the caret of [asked].
final class _Answer {
  const _Answer(this.asked, this.entries);

  static final _name = RegExp(r"^[\p{L}\p{N}_]+$", unicode: true);

  final TextEditingValue asked;
  final List<skir.FormulaCompletion> entries;

  /// The entries that still fit [now]: all of them in the same text, and those
  /// the word goes on to spell after more of it was typed. Any other change
  /// needs a new answer.
  List<skir.FormulaCompletion> offeredIn(TextEditingValue now) {
    if (!now.selection.isValid || !now.selection.isCollapsed) return const [];
    final from = asked.selection.extentOffset;
    final caret = now.selection.extentOffset;
    if (caret == from && now.text == asked.text) return entries;
    if (caret <= from) return const [];
    final added = now.text.substring(from, caret);
    if (!_name.hasMatch(added) ||
        now.text != asked.text.replaceRange(from, from, added)) {
      return const [];
    }
    return [
      for (final entry in entries)
        if (entry.spells(now.text.substring(entry.replace.start, caret)))
          entry.stretchedBy(added.length),
    ];
  }
}

extension on skir.FormulaCompletion {
  /// Whether [source] already says this.
  bool isWrittenIn(String source) =>
      replace.end <= source.length &&
      source.substring(replace.start, replace.end) == insert;

  /// Whether [typed] begins this entry or the name after its dot. The dot
  /// before a member is part of what is replaced where it becomes a safe read.
  bool spells(String typed) {
    final word = typed.replaceFirst(RegExp(r"^\."), "").toLowerCase();
    final name = label.toLowerCase();
    return name.startsWith(word) || name.split(".").last.startsWith(word);
  }

  skir.FormulaCompletion stretchedBy(int length) => skir.FormulaCompletion(
    label: label,
    kind: kind,
    detail: detail,
    insert: insert,
    replace: skir.FormulaTextSpan(
      start: replace.start,
      end: replace.end + length,
    ),
  );
}

class _CompletionList extends StatelessWidget {
  const _CompletionList({
    required this.offered,
    required this.highlighted,
    required this.onHighlight,
    required this.onChosen,
  });

  final List<skir.FormulaCompletion> offered;
  final int? highlighted;
  final ValueChanged<int> onHighlight;
  final ValueChanged<skir.FormulaCompletion> onChosen;

  @override
  Widget build(BuildContext context) => TextFieldTapRegion(
    child: Material(
      elevation: 1,
      color: context.colors.surfaceRaised,
      shape: context.shapes.mediumShape,
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        label: formulaCompletionsSemanticLabel,
        container: true,
        explicitChildNodes: true,
        // Every row is laid out, so the highlight can scroll to any of them.
        child: SingleChildScrollView(
          padding: EdgeInsets.all(context.spacing.space1),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, entry) in offered.indexed)
                _CompletionRow(
                  entry: entry,
                  highlighted: index == highlighted,
                  onHighlight: () => onHighlight(index),
                  onChosen: () => onChosen(entry),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CompletionRow extends HookWidget {
  const _CompletionRow({
    required this.entry,
    required this.highlighted,
    required this.onHighlight,
    required this.onChosen,
  });

  final skir.FormulaCompletion entry;
  final bool highlighted;
  final VoidCallback onHighlight;
  final VoidCallback onChosen;

  @override
  Widget build(BuildContext context) {
    useEffect(() {
      if (!highlighted) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final row = context.mounted ? context.findRenderObject() : null;
        if (row == null) return;
        // Only the list may scroll: the scrollables around the field do not
        // hold this row, which is laid out in the overlay.
        final list = Scrollable.of(context).position;
        for (final policy in [
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ]) {
          unawaited(list.ensureVisible(row, alignmentPolicy: policy));
        }
      });
      return null;
    }, [highlighted]);
    final theme = Theme.of(context);
    final detail = entry.detail ?? _kindLabel(entry.kind);
    return MouseRegion(
      // A list that scrolls below a resting mouse enters rows without a move.
      onHover: (_) => onHighlight(),
      child: MergeSemantics(
        child: Semantics(
          selected: highlighted,
          child: MenuItemButton(
            requestFocusOnHover: false,
            style: MenuItemButton.styleFrom(
              backgroundColor: highlighted
                  ? theme.colorScheme.onSurface.withValues(alpha: 0.12)
                  : null,
            ),
            onPressed: onChosen,
            child: Text.rich(
              TextSpan(
                text: entry.label,
                children: [
                  if (detail != null)
                    TextSpan(
                      text: "  $detail",
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }
}

/// What an entry without a type is; null when its label says enough.
String? _kindLabel(skir.FormulaCompletionKind kind) => switch (kind) {
  skir.FormulaCompletionKind.type => "Type",
  skir.FormulaCompletionKind.function => "Function",
  _ => null,
};
