import "package:typewriter_panel/typewriter_panel.dart";

/// One choice or action of a [SelectorMenu].
@immutable
class SelectorEntry {
  const SelectorEntry({
    required this.label,
    required this.onSelected,
    this.icon,
    this.detail,
    this.checked = false,
  });

  final String label;
  final Widget? icon;

  /// Tells more about the entry, such as its status, at the end of its row.
  final Widget? detail;

  /// Whether this is the current choice.
  final bool checked;
  final VoidCallback onSelected;
}

/// Entries that belong together. A line separates it from the section above,
/// unless [title] already does.
@immutable
class SelectorSection {
  const SelectorSection({required this.entries, this.title});

  final String? title;
  final List<SelectorEntry> entries;
}

/// The searchable menu of every selector.
///
/// Focus stays in the search field, so typing always filters. The arrow keys
/// move the highlight, Enter chooses it, and the pointer moves the same
/// highlight. The menu opens on the current choice.
class SelectorMenu extends StatefulWidget {
  const SelectorMenu({
    required this.sections,
    required this.searchHint,
    this.emptyMessage = "Nothing to choose from",
    super.key,
  });

  final List<SelectorSection> sections;
  final String searchHint;

  /// Shown when there are no entries, before any search.
  final String emptyMessage;

  @override
  State<SelectorMenu> createState() => _SelectorMenuState();
}

class _SelectorMenuState extends State<SelectorMenu> {
  static const _width = 300.0;

  final _query = TextEditingController();
  final _scroll = ScrollController();
  final _highlightedRow = GlobalKey();
  late final _focus = FocusNode(
    debugLabel: "Selector search",
    onKeyEvent: _keyPressed,
  );
  late int _highlighted = max(0, _entries.indexWhere((entry) => entry.checked));

  List<SelectorSection> get _sections {
    final query = _query.text.trim().toLowerCase();
    return [
      for (final section in widget.sections)
        if (section.entries
                .where((entry) => entry.label.toLowerCase().contains(query))
                .toList()
            case final entries when entries.isNotEmpty)
          SelectorSection(title: section.title, entries: entries),
    ];
  }

  List<SelectorEntry> get _entries => [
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
    _highlight((_highlighted + by) % count);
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
    final direction = FieldCommands.highlightResult.read(event)?.argument;
    if (next || direction == TraversalDirection.down) {
      _step(1);
      return KeyEventResult.handled;
    }
    if (previous || direction == TraversalDirection.up) {
      _step(-1);
      return KeyEventResult.handled;
    }
    if (FieldCommands.useResult.read(event) != null) {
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
    if (index < entries.length) entries[index].onSelected();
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
        _buildSearch(context),
        SizedBox(
          height: 1,
          child: ColoredBox(color: context.colors.borderSubtle),
        ),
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
    return context.isMobile ? menu : SizedBox(width: _width, child: menu);
  }

  Widget _buildSearch(BuildContext context) => DefaultTextEditingShortcuts(
    child: TextField(
      controller: _query,
      focusNode: _focus,
      autofocus: true,
      style: Theme.of(context).textTheme.bodyMedium,
      onChanged: (_) {
        setState(() => _highlighted = 0);
        if (_scroll.hasClients) _scroll.jumpTo(0);
      },
      decoration: InputDecoration(
        isDense: true,
        filled: false,
        hintText: widget.searchHint,
        hintStyle: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: context.colors.contentSecondary),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: EdgeInsets.symmetric(vertical: context.spacing.space3),
        // Lines up with the icons and labels of the entries below. Material
        // adds a small gap of its own before the text.
        prefixIcon: Padding(
          padding: EdgeInsets.only(
            left: menuPadding + context.spacing.space2,
            right: 6,
          ),
          child: Icon(
            Icons.search,
            size: 18,
            color: context.colors.contentSecondary,
          ),
        ),
        prefixIconConstraints: const BoxConstraints(),
      ),
    ),
  );

  Widget _buildEntry(
    SelectorEntry entry,
    int index, {
    required bool reserveIcon,
  }) {
    final highlighted = index == _highlighted;
    return KeyedSubtree(
      key: highlighted ? _highlightedRow : null,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        // Only real movement moves the highlight, so rows that scroll under a
        // resting pointer do not take it from the keyboard.
        onHover: (_) => _highlight(index),
        child: MergeSemantics(
          child: Semantics(
            button: true,
            selected: entry.checked,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: entry.onSelected,
              child: MenuRow(
                label: entry.label,
                icon: entry.icon,
                reserveIcon: reserveIcon,
                highlighted: highlighted,
                checked: entry.checked,
                trailing: entry.detail,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
