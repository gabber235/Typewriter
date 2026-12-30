import "package:typewriter_panel/typewriter_panel.dart";

/// Looks for words in one formula.
final class FormulaSearch extends ChangeNotifier {
  FormulaSearch(this.session) {
    session.addListener(_look);
    words.addListener(_look);
  }

  final FormulaSession session;
  final words = TextEditingController();

  var _open = false;
  List<TextRange> _found = const [];
  int? _current;

  bool get isOpen => _open;
  List<TextRange> get found => _open ? _found : const [];

  /// The one of [found] the person is at.
  int? get current => _open ? _current : null;

  /// Starts with what is selected, as that is what a person looks for more of.
  void open() {
    final selected = session.text.selection;
    if (selected.isValid && !selected.isCollapsed) {
      final text = selected.textInside(session.text.text);
      if (!text.contains("\n")) words.text = text;
    }
    words.selection = TextSelection(
      baseOffset: 0,
      extentOffset: words.text.length,
    );
    _open = true;
    _look();
    notifyListeners();
  }

  void close() {
    _open = false;
    notifyListeners();
  }

  void _look() {
    if (!_open) return;
    final word = words.text;
    final found = word.isEmpty
        ? const <TextRange>[]
        : [
            // A copy in lower case can be longer, and its places are others.
            for (final match in RegExp(
              RegExp.escape(word),
              caseSensitive: false,
              unicode: true,
            ).allMatches(session.text.text))
              TextRange(start: match.start, end: match.end),
          ];
    if (listEquals(found, _found)) return;
    _found = found;
    _current = null;
    notifyListeners();
  }

  /// Goes [step] further, and around at the end.
  void go(int step) {
    if (_found.isEmpty) return;
    final caret = session.text.selection.start;
    final from =
        _current ??
        (step > 0
            ? _found.where((it) => it.start < caret).length - 1
            : _found.where((it) => it.start < caret).length);
    final next = _current = (from + step) % _found.length;
    session.select(_found[next]);
    notifyListeners();
  }

  @override
  void dispose() {
    session.removeListener(_look);
    words.dispose();
    super.dispose();
  }
}

/// Types what a person looks for, and goes from one place to the next.
class FormulaSearchBar extends HookWidget {
  const FormulaSearchBar({
    required this.search,
    required this.onClosed,
    super.key,
  });

  final FormulaSearch search;
  final VoidCallback onClosed;

  @override
  Widget build(BuildContext context) {
    useListenable(search);
    void close() {
      search.close();
      onClosed();
    }

    final count = search.found.length;
    final current = search.current;
    final said = search.words.text.isEmpty
        ? null
        : count == 0
        ? "Not found"
        : current == null
        ? "$count found"
        : "${current + 1} of $count";
    return Row(
      spacing: context.spacing.space1,
      children: [
        Expanded(
          child: EditorTextField(
            controller: search.words,
            autofocus: true,
            semanticLabel: "Find in the formula",
            look: FieldLook(
              hint: "Find in the formula",
              leading: const Icon(Icons.search_rounded),
              trailing: [
                if (said != null)
                  Text(said, style: helperTextStyleOf(context).resolve({})),
              ],
            ),
            events: FieldEvents(onDismiss: close),
            keys: FieldKeys(
              typing: [
                ActionShortcut(
                  command: SearchCommands.useResult,
                  label: "Next one",
                  priority: 1000,
                  onInvoke: (_) => search.go(1),
                ),
                ActionShortcut.direction(
                  command: SearchCommands.highlightResult,
                  label: "Next or previous one",
                  priority: 999,
                  onDirection: (_, direction) =>
                      search.go(direction == TraversalDirection.up ? -1 : 1),
                ),
              ],
            ),
          ),
        ),
        Button.icon(
          label: "Previous one",
          icon: const Icon(Icons.keyboard_arrow_up_rounded),
          onPressed: count == 0 ? null : () => search.go(-1),
        ),
        Button.icon(
          label: "Next one",
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          onPressed: count == 0 ? null : () => search.go(1),
        ),
        Button.icon(
          label: "Close the search",
          icon: const Icon(Icons.close_rounded),
          onPressed: close,
        ),
      ],
    );
  }
}
