import "package:typewriter_panel/typewriter_panel.dart";
import "package:widgetbook_workspace/data/authoring/published_catalog.dart";
import "package:widgetbook_workspace/support/explorer/catalog_lines.dart";

/// The list of everything a catalog holds, to walk through with the keyboard or
/// to search. The part the cursor comes to is the one that shows.
class CatalogBrowser extends StatefulWidget {
  const CatalogBrowser({
    required this.parts,
    required this.chosen,
    required this.onChosen,
    this.focusNode,
    super.key,
  });

  final List<PublishedPart> parts;
  final PublishedPart chosen;
  final ValueChanged<PublishedPart> onChosen;

  /// Has the keyboard while a person walks through the list.
  final FocusNode? focusNode;

  @override
  State<CatalogBrowser> createState() => _CatalogBrowserState();
}

class _CatalogBrowserState extends State<CatalogBrowser> {
  final _query = TextEditingController();
  final _scroll = ScrollController();
  final _ownFocus = FocusNode(debugLabel: "Catalog");
  final _find = InputFieldController();

  var _order = CatalogOrder.everything;
  var _onlyUnseen = false;
  final _open = <String>{};
  late String _cursor = widget.chosen.key;

  FocusNode get _focus => widget.focusNode ?? _ownFocus;

  late final int _unseen = widget.parts
      .where((it) => it.example is UnseenPart)
      .length;

  Iterable<PublishedPart> get _parts => _onlyUnseen
      ? widget.parts.where((it) => it.example is UnseenPart)
      : widget.parts;

  /// A search goes through everything, whatever the list is arranged by.
  bool get _searching => _query.text.trim().isNotEmpty;

  List<CatalogLine> get _lines => _searching
      ? partsFound(_parts, _query.text)
      : catalogLines(_parts, order: _order, open: _open);

  @override
  void initState() {
    super.initState();
    _openAround(widget.chosen);
    _query.addListener(_searched);
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    _ownFocus.dispose();
    _find.dispose();
    super.dispose();
  }

  var _searchedFor = "";

  void _searched() {
    if (_query.text == _searchedFor) return;
    setState(() => _searchedFor = _query.text);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (!_searching) _goToChosen();
  }

  /// Ends the search and goes back to the list.
  void _clear() {
    _query.clear();
    _focus.requestFocus();
  }

  void _openAround(PublishedPart part) {
    final folders = _order.foldersOf(part) ?? const <String>[];
    for (var depth = 1; depth <= folders.length; depth++) {
      _open.add(CatalogFolderLine.keyOf(folders.take(depth).toList()));
    }
  }

  void _arrange(CatalogOrder order) {
    _order = order;
    _open.clear();
    _goToChosen();
  }

  /// Brings the cursor to the chosen part, or to the first line of a list that
  /// leaves it out.
  void _goToChosen() {
    setState(() {
      _openAround(widget.chosen);
      final listed = _order.foldersOf(widget.chosen) != null;
      _cursor = listed
          ? widget.chosen.key
          : _lines.firstOrNull?.key ?? widget.chosen.key;
    });
    _reveal();
  }

  /// Goes to the first match, wherever the cursor was.
  void _goToMatch() {
    _focus.requestFocus();
    final first = _lines.whereType<CatalogPartLine>().firstOrNull;
    if (first != null) _go(first);
  }

  void _go(CatalogLine line) {
    setState(() => _cursor = line.key);
    if (line case CatalogPartLine(:final part)) widget.onChosen(part);
    _reveal();
  }

  void _toggle(CatalogFolderLine line) => setState(() {
    _cursor = line.key;
    line.open ? _open.remove(line.key) : _open.add(line.key);
  });

  /// Brings the line of the cursor into sight, a little away from the edges.
  void _reveal() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_scroll.hasClients) return;
    final at = _lines.indexWhere((line) => line.key == _cursor);
    if (at < 0) return;
    final height = _rowHeight(context);
    final position = _scroll.position;
    final top = (at - 1) * height;
    final bottom = (at + 2) * height - position.viewportDimension;
    final target = position.pixels > top
        ? top
        : position.pixels < bottom
        ? bottom
        : position.pixels;
    _scroll.jumpTo(clampDouble(target, 0, max(0, position.maxScrollExtent)));
  });

  void _move(TraversalDirection direction) {
    final lines = _lines;
    if (lines.isEmpty) return;
    final at = lines.indexWhere((line) => line.key == _cursor);
    final line = at < 0 ? null : lines[at];
    switch (direction) {
      case TraversalDirection.down:
        if (at + 1 < lines.length) _go(lines[at + 1]);
      case TraversalDirection.up:
        at <= 0 ? _find.inputFocusNode.requestFocus() : _go(lines[at - 1]);
      case TraversalDirection.right:
        switch (line) {
          case CatalogFolderLine(open: false):
            _toggle(line);
          case CatalogFolderLine() when at + 1 < lines.length:
            _go(lines[at + 1]);
          default:
        }
      case TraversalDirection.left:
        switch (line) {
          case CatalogFolderLine(open: true):
            _toggle(line);
          case CatalogFolderLine(:final path) when path.length > 1:
            _goToKey(
              lines,
              CatalogFolderLine.keyOf(path.take(path.length - 1).toList()),
            );
          case CatalogPartLine(:final folder?):
            _goToKey(lines, folder);
          default:
        }
    }
  }

  void _goToKey(List<CatalogLine> lines, String key) {
    final line = lines.firstWhereOrNull((line) => line.key == key);
    if (line != null) _go(line);
  }

  @override
  Widget build(BuildContext context) {
    final space = context.spacing;
    final lines = _lines;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: space.space3,
      children: [
        EditorTextField(
          controller: _query,
          inputFieldController: _find,
          semanticLabel: "Find in the catalog",
          look: FieldLook(
            hint: "Find by name or description",
            leading: const Icon(Icons.search_rounded),
            trailing: [
              if (_searching)
                Button.icon(
                  label: "Clear the search",
                  icon: const Icon(Icons.close_rounded),
                  size: ButtonSize.small,
                  onPressed: _clear,
                ),
            ],
          ),
          events: FieldEvents(onDismiss: _searching ? _clear : null),
          keys: FieldKeys(
            typing: [
              ActionShortcut.direction(
                command: SearchCommands.highlightResult,
                priority: 100,
                show: false,
                onDirection: (_, direction) {
                  if (direction != TraversalDirection.down) return;
                  _searching ? _goToMatch() : _focus.requestFocus();
                },
              ),
            ],
          ),
        ),
        Stack(
          children: [
            // Keeps its room, so the list stays where it is.
            Visibility(
              visible: !_searching,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: FittingChoices(
                semanticLabel: "List",
                choices: [
                  for (final order in CatalogOrder.values)
                    Choice(value: order, label: order.label, note: order.note),
                ],
                selected: _order,
                onSelected: _arrange,
              ),
            ),
            if (_searching)
              Positioned.fill(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    switch (lines.length) {
                      0 => "No matches",
                      1 => "1 match",
                      final count => "$count matches",
                    },
                    style: context.theme.textTheme.labelMedium?.copyWith(
                      color: context.colors.contentSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
        Expanded(child: lines.isEmpty ? _nothing(context) : _list(lines)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ToggleChip(
              label: "Only what cannot be shown ($_unseen)",
              icon: const Icon(Icons.visibility_off_rounded),
              tooltip: "Lists the parts that no example shows. Each says why.",
              selected: _onlyUnseen,
              onChanged: _unseen == 0
                  ? null
                  : (only) {
                      setState(() => _onlyUnseen = only);
                      _reveal();
                    },
            ),
          ),
        ),
      ],
    );
  }

  /// Says that nothing matches, and leads to what the list leaves out.
  Widget _nothing(BuildContext context) {
    final others = _onlyUnseen && _searching
        ? partsFound(widget.parts, _query.text).length
        : 0;
    return SingleChildScrollView(
      padding: EdgeInsets.all(context.spacing.space4),
      child: Column(
        spacing: context.spacing.space3,
        children: [
          Text(
            _searching
                ? "Nothing here matches “${_query.text.trim()}”."
                : "All of these can be shown.",
            textAlign: TextAlign.center,
            style: context.theme.textTheme.bodyMedium?.copyWith(
              color: context.colors.contentSecondary,
            ),
          ),
          if (others > 0)
            Button(
              label: others == 1
                  ? "1 match that can be shown"
                  : "$others matches that can be shown",
              size: ButtonSize.small,
              onPressed: () {
                setState(() => _onlyUnseen = false);
                _goToMatch();
              },
            ),
        ],
      ),
    );
  }

  /// A line grows with the text in it.
  static double _rowHeight(BuildContext context) {
    final style = context.theme.textTheme.labelLarge!;
    final text = MediaQuery.textScalerOf(context)
        .scale(style.fontSize! * (style.height ?? 1.4));
    return max(NavigationRowFace.height, text + context.spacing.space2);
  }

  Widget _list(List<CatalogLine> lines) => Actions(
    actions: {
      DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
        onInvoke: (intent) {
          _move(intent.direction);
          return null;
        },
      ),
      ActivateIntent: CallbackAction<ActivateIntent>(
        onInvoke: (_) {
          final line = lines.firstWhereOrNull((line) => line.key == _cursor);
          if (line is CatalogFolderLine) _toggle(line);
          return null;
        },
      ),
      if (_searching)
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (_) {
            _clear();
            return null;
          },
        ),
    },
    child: Focus(
      focusNode: _focus,
      autofocus: true,
      child: ListenableBuilder(
        listenable: _focus,
        builder: (context, _) => FadingEdges(
          child: GlidingSelection(
            ring: _focus.hasFocus ? context.colors.focusRing : null,
            child: ListView.builder(
              controller: _scroll,
              itemExtent: _rowHeight(context),
              itemCount: lines.length,
              itemBuilder: (context, index) => _CatalogRow(
                key: ValueKey(lines[index].key),
                line: lines[index],
                chosen: lines[index].key == _cursor,
                onPressed: () {
                  _focus.requestFocus();
                  switch (lines[index]) {
                    case final CatalogFolderLine folder:
                      _toggle(folder);
                    case final line:
                      _go(line);
                  }
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A [ChoiceBar] as wide as its place, which gets smaller where its words have
/// no room.
class FittingChoices<T extends Object> extends StatelessWidget {
  const FittingChoices({
    required this.semanticLabel,
    required this.choices,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final String semanticLabel;
  final List<Choice<T>> choices;
  final T? selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: max(constraints.maxWidth, ChoiceBar.widthFor(context, choices)),
        child: ChoiceBar(
          semanticLabel: semanticLabel,
          choices: choices,
          selected: selected,
          onSelected: onSelected,
        ),
      ),
    ),
  );
}

/// One line of the list. The list itself has the keyboard, so a line never
/// takes it.
class _CatalogRow extends StatelessWidget {
  const _CatalogRow({
    required this.line,
    required this.chosen,
    required this.onPressed,
    super.key,
  });

  final CatalogLine line;
  final bool chosen;
  final VoidCallback onPressed;

  static const _step = 14.0;

  @override
  Widget build(BuildContext context) {
    final quiet = context.colors.contentSecondary;
    final face = switch (line) {
      CatalogFolderLine(:final name, :final count, :final open) =>
        NavigationRowFace(
          icon: AnimatedRotation(
            turns: open ? 0.25 : 0,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            child: const Icon(Icons.chevron_right_rounded),
          ),
          label: name,
          selected: chosen,
          trailing: Text(
            "$count",
            style: context.theme.textTheme.labelMedium?.copyWith(color: quiet),
          ),
        ),
      CatalogPartLine(:final part, :final folder) => NavigationRowFace(
        icon: part.icon,
        label: part.name,
        selected: chosen,
        trailing: switch (part.example) {
          // No folder around it says what it is.
          _ when folder == null => CatalogKind(
            part.kind,
            seen: part.example is! UnseenPart,
          ),
          UnseenPart() => const _Unseen(),
          _ => null,
        },
      ),
    };
    return Padding(
      padding: EdgeInsetsDirectional.only(start: line.depth * _step),
      child: ExcludeFocus(
        child: Pressable(
          radius: context.shapes.medium,
          selected: chosen,
          onPressed: onPressed,
          child: face,
        ),
      ),
    );
  }
}

/// Says at the end of a line what sort of part it is, since several share a
/// name.
class CatalogKind extends StatelessWidget {
  const CatalogKind(this.name, {required this.seen, super.key});

  final String name;

  /// Whether the panel can show it.
  final bool seen;

  static const _widest = 130.0;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: _widest),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: context.spacing.space1,
      children: [
        Flexible(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.theme.textTheme.labelSmall?.copyWith(
              color: context.colors.contentSecondary,
            ),
          ),
        ),
        if (!seen) const _Unseen(),
      ],
    ),
  );
}

class _Unseen extends StatelessWidget {
  const _Unseen();

  @override
  Widget build(BuildContext context) => Icon(
    Icons.visibility_off_rounded,
    size: 16,
    color: context.colors.contentSecondary,
    semanticLabel: "Cannot be shown",
  );
}
