import "package:typewriter_panel/typewriter_panel.dart";

/// One row of a [ChoiceMenu].
@immutable
class ChoiceMenuEntry {
  const ChoiceMenuEntry({
    required this.label,
    required this.onSelected,
    this.icon,
    this.detail,
    this.content,
    this.checked = false,
    this.enabled = true,
    this.note,
  });

  final String label;
  final Widget? icon;

  /// Tells more about the entry, such as its status, at the end of its row.
  final Widget? detail;

  /// Draws the entry instead of [label].
  final Widget? content;

  /// Whether this is the current choice.
  final bool checked;
  final bool enabled;

  /// Says why it cannot be chosen.
  final String? note;
  final VoidCallback onSelected;
}

/// Entries that belong together. A line separates it from the section above,
/// unless [title] already does.
@immutable
class ChoiceMenuSection {
  const ChoiceMenuSection({required this.entries, this.title});

  final String? title;
  final List<ChoiceMenuEntry> entries;
}

/// The list behind everything that lets a person choose: dropdowns, the
/// selectors in the app bar and the picker of several choices.
///
/// A short list has no search, so the keys that move through the panel move the
/// highlight. A long list starts with a search field that keeps the keyboard:
/// typing filters, and the arrow keys move the highlight. Enter chooses, the
/// pointer moves the same highlight, and the list opens on the current choice.
class ChoiceMenu extends StatefulWidget {
  const ChoiceMenu({
    required this.sections,
    this.searchHint = "Search",
    this.searchable,
    this.several = false,
    this.emptyMessage = "Nothing to choose from",
    this.typedLabel,
    this.onTyped,
    this.onLeave,
    this.width = 300,
    super.key,
  }) : assert((typedLabel == null) == (onTyped == null));

  final List<ChoiceMenuSection> sections;
  final String searchHint;

  /// Whether there is a search field. Null gives one to a list too long to see
  /// at a glance.
  final bool? searchable;

  /// Whether the entries are ticked one by one instead of ending the choice.
  final bool several;

  /// Shown when there are no entries, before any search.
  final String emptyMessage;

  /// Offers what was typed as a choice of its own, under this name.
  final String Function(String typed)? typedLabel;
  final ValueChanged<String>? onTyped;

  /// Goes on to the next or previous control, when the list belongs to a field
  /// in a form.
  final void Function({required bool forward})? onLeave;
  final double width;

  /// The most entries a person takes in without searching.
  static const _glance = 8;

  @override
  State<ChoiceMenu> createState() => _ChoiceMenuState();
}

class _ChoiceMenuState extends State<ChoiceMenu> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  final _highlightedRow = GlobalKey();
  late final _focus = FocusNode(debugLabel: "Choices", onKeyEvent: _keyPressed);
  late int _highlighted = max(0, _entries.indexWhere((entry) => entry.checked));

  /// Stays the same while the menu is open, so the search never disappears
  /// under a person's hands.
  late final bool _searches =
      widget.searchable ??
      widget.onTyped != null ||
          widget.sections.fold(0, (sum, it) => sum + it.entries.length) >
              ChoiceMenu._glance;

  String get _typed => _query.text.trim();

  /// The row that uses what was typed, unless a choice already says that.
  ChoiceMenuEntry? get _typedEntry {
    final onTyped = widget.onTyped;
    if (onTyped == null || _typed.isEmpty) return null;
    final known = widget.sections
        .expand((section) => section.entries)
        .any((entry) => entry.label.toLowerCase() == _typed.toLowerCase());
    if (known) return null;
    final typed = _typed;
    return ChoiceMenuEntry(
      label: widget.typedLabel!(typed),
      icon: const Icon(Icons.keyboard_return_rounded),
      onSelected: () => onTyped(typed),
    );
  }

  List<ChoiceMenuSection> get _sections {
    final query = _query.text.trim().toLowerCase();
    return [
      for (final section in widget.sections)
        if (section.entries
                .where((entry) => entry.label.toLowerCase().contains(query))
                .toList()
            case final entries when entries.isNotEmpty)
          ChoiceMenuSection(title: section.title, entries: entries),
      if (_typedEntry case final typed?) ChoiceMenuSection(entries: [typed]),
    ];
  }

  List<ChoiceMenuEntry> get _entries => [
    for (final section in _sections) ...section.entries,
  ];

  @override
  void initState() {
    super.initState();
    _reveal();
  }

  @override
  void dispose() {
    _focus.dispose();
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _highlight(int index) {
    if (index == _highlighted) return;
    setState(() => _highlighted = index);
  }

  void _step(int by) {
    final count = _entries.length;
    if (count == 0) return;
    final entries = _entries;
    var next = _highlighted;
    for (var tried = 0; tried < count; tried++) {
      next = (next + by) % count;
      if (entries[next].enabled) break;
    }
    _highlight(next);
    if (_highlighted == 0 && _scroll.hasClients) _scroll.jumpTo(0);
    if (_highlighted == count - 1 && _scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
    _reveal();
  }

  /// Scrolls no further than needed to show the highlighted row.
  void _reveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _highlightedRow.currentContext?.findRenderObject();
      if (!mounted || row == null || !_scroll.hasClients) return;
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        unawaited(_scroll.position.ensureVisible(row, alignmentPolicy: policy));
      }
    });
  }

  KeyEventResult _keyPressed(FocusNode node, KeyEvent event) {
    final bindings = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(keyBindingsProvider);
    final next = bindings.read(NavigationCommands.next, event) != null;
    final previous = bindings.read(NavigationCommands.previous, event) != null;
    if (event is KeyUpEvent || isCombinationHeld && !next && !previous) {
      return KeyEventResult.ignored;
    }
    // An input method uses these keys itself while it composes a word.
    final composing = _query.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.skipRemainingHandlers;
    }
    if (widget.onLeave case final leave? when next || previous) {
      leave(forward: next);
      return KeyEventResult.handled;
    }
    final arrow = FieldCommands.highlightResult.read(event)?.argument;
    // Without a search, letters do not write anything.
    bool goes(DirectionCommand command) =>
        !_searches && bindings.read(command, event) != null;
    if (next ||
        arrow == TraversalDirection.down ||
        goes(NavigationCommands.goDown)) {
      _step(1);
      return KeyEventResult.handled;
    }
    if (previous ||
        arrow == TraversalDirection.up ||
        goes(NavigationCommands.goUp)) {
      _step(-1);
      return KeyEventResult.handled;
    }
    if (FieldCommands.useResult.read(event) != null ||
        !_searches && FieldCommands.selectResult.read(event) != null) {
      // Holding the key that opened the menu must not choose from it.
      if (event is KeyDownEvent) _choose(_highlighted);
      return KeyEventResult.handled;
    }
    // The text field would otherwise keep Escape to itself.
    if (NavigationCommands.dismiss.read(event) != null) {
      Actions.maybeInvoke(context, const DismissIntent());
      return KeyEventResult.handled;
    }
    // Letters belong to the search, never to a shortcut of the page behind.
    final character = event.character;
    if (character != null && character.codeUnitAt(0) >= 0x20) {
      return KeyEventResult.skipRemainingHandlers;
    }
    return KeyEventResult.ignored;
  }

  void _choose(int index) {
    final entries = _entries;
    if (index >= entries.length || !entries[index].enabled) return;
    entries[index].onSelected();
  }

  @override
  Widget build(BuildContext context) {
    final sections = _sections;
    final reserveIcon = _entries.any((entry) => entry.icon != null);
    // The entries can change while the menu is open.
    _highlighted = _highlighted.clamp(0, max(0, _entries.length - 1));

    final rows = <Widget Function()>[];
    var index = 0;
    for (final (position, section) in sections.indexed) {
      if (section.title case final title?) {
        rows.add(() => MenuHeading(label: title));
      } else if (position > 0) {
        rows.add(() => const MenuDivider());
      }
      for (final entry in section.entries) {
        final own = index++;
        rows.add(() => _buildEntry(entry, own, reserveIcon: reserveIcon));
      }
    }

    final menu = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_searches) ...[
          _buildSearch(context),
          SizedBox(
            height: 1,
            child: ColoredBox(color: context.colors.borderSubtle),
          ),
        ],
        if (rows.isEmpty)
          Padding(
            padding: EdgeInsets.all(context.spacing.space4),
            child: Text(
              _query.text.trim().isEmpty
                  ? widget.emptyMessage
                  : "Nothing matches “${_query.text.trim()}”",
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.colors.contentSecondary),
            ),
          )
        else
          Flexible(
            child: ListView.builder(
              controller: _scroll,
              shrinkWrap: true,
              padding: const EdgeInsets.all(menuPadding),
              itemCount: rows.length,
              itemBuilder: (context, index) => rows[index](),
            ),
          ),
      ],
    );
    final body = _searches
        ? menu
        : Focus(
            focusNode: _focus,
            autofocus: true,
            includeSemantics: false,
            child: menu,
          );
    return context.isMobile ? body : SizedBox(width: widget.width, child: body);
  }

  Widget _buildSearch(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    // Lines up with the icons and labels of the entries below.
    return DefaultTextEditingShortcuts(
      child: Row(
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: menuPadding + context.spacing.space2,
              right: 10,
            ),
            child: Icon(
              Icons.search,
              size: 18,
              color: context.colors.contentSecondary,
            ),
          ),
          Expanded(
            child: TextField(
              controller: _query,
              focusNode: _focus,
              autofocus: true,
              style: style,
              onChanged: (_) {
                setState(() => _highlighted = 0);
                if (_scroll.hasClients) _scroll.jumpTo(0);
              },
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                hintText: widget.searchHint,
                hintStyle: style?.copyWith(
                  color: context.colors.contentSecondary,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(
                  vertical: context.spacing.space3,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntry(
    ChoiceMenuEntry entry,
    int index, {
    required bool reserveIcon,
  }) {
    final highlighted = index == _highlighted;
    final enabled = entry.enabled;
    final row = MenuRow(
      label: entry.label,
      content: entry.content,
      icon: widget.several && entry.onSelected != _typedEntry?.onSelected
          ? CheckMark(
              value: entry.checked,
              size: 18,
              touch: ControlTouch(
                reach: highlighted && enabled ? 1 : 0,
                press: 0,
                ring: false,
              ),
            )
          : entry.icon,
      reserveIcon: reserveIcon,
      enabled: enabled,
      highlighted: highlighted && enabled,
      checked: entry.checked && !widget.several,
      // Without its reason an unavailable entry only looks broken.
      trailing:
          entry.detail ??
          (enabled || entry.note == null ? null : Text(entry.note!)),
    );
    return KeyedSubtree(
      key: highlighted ? _highlightedRow : null,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        // Only real movement moves the highlight, so rows that scroll under a
        // resting pointer do not take it from the keyboard.
        onHover: enabled ? (_) => _highlight(index) : null,
        child: MergeSemantics(
          child: Semantics(
            button: true,
            enabled: enabled,
            selected: widget.several ? null : entry.checked,
            checked: widget.several ? entry.checked : null,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: enabled ? entry.onSelected : null,
              child: entry.note == null || !enabled
                  ? row
                  : Tooltip(message: entry.note, child: row),
            ),
          ),
        ),
      ),
    );
  }
}
