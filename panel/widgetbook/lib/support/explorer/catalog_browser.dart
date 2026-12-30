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

  var _order = CatalogOrder.source;
  var _onlyUnseen = false;
  final _open = <String>{};
  late String _cursor = widget.chosen.key;

  FocusNode get _focus => widget.focusNode ?? _ownFocus;

  late final int _unseen = widget.parts
      .where((it) => it.example is UnseenPart)
      .length;

  List<CatalogLine> get _lines => catalogLines(
    _onlyUnseen
        ? widget.parts.where((it) => it.example is UnseenPart)
        : widget.parts,
    order: _order,
    open: _open,
    words: _query.text,
  );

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
    if (_query.text.isEmpty) _reveal();
  }

  void _openAround(PublishedPart part) {
    final folders = _order.foldersOf(part) ?? const <String>[];
    for (var depth = 1; depth <= folders.length; depth++) {
      _open.add(CatalogFolderLine.keyOf(folders.take(depth).toList()));
    }
  }

  void _arrange(CatalogOrder order) {
    setState(() {
      _order = order;
      _open.clear();
      _openAround(widget.chosen);
      final folders = order.foldersOf(widget.chosen);
      _cursor = widget.chosen.key;
      if (folders == null) _cursor = _lines.firstOrNull?.key ?? _cursor;
    });
    _reveal();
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
    const height = NavigationRowFace.height;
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
          case CatalogFolderLine(open: true) when _query.text.isEmpty:
            _toggle(line);
          case CatalogFolderLine(:final path) when path.length > 1:
            _goToKey(
              lines,
              CatalogFolderLine.keyOf(path.take(path.length - 1).toList()),
            );
          case CatalogPartLine(:final folder):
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
          look: const FieldLook(
            hint: "Find by name or description",
            leading: Icon(Icons.search_rounded),
          ),
          keys: FieldKeys(
            typing: [
              ActionShortcut.direction(
                command: SearchCommands.highlightResult,
                priority: 100,
                show: false,
                onDirection: (_, direction) {
                  if (direction != TraversalDirection.down) return;
                  _focus.requestFocus();
                  final first = _lines.whereType<CatalogPartLine>().firstOrNull;
                  if (_query.text.isNotEmpty && first != null) _go(first);
                },
              ),
            ],
          ),
        ),
        ChoiceBar(
          semanticLabel: "Arranged by",
          choices: [
            for (final order in CatalogOrder.values)
              Choice(value: order, label: order.label),
          ],
          selected: _order,
          onSelected: _arrange,
        ),
        Expanded(child: lines.isEmpty ? _nothing(context) : _list(lines)),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ToggleChip(
            label: "$_unseen of ${widget.parts.length} cannot be shown",
            selected: _onlyUnseen,
            onChanged: _unseen == 0
                ? null
                : (only) {
                    setState(() => _onlyUnseen = only);
                    _reveal();
                  },
          ),
        ),
      ],
    );
  }

  Widget _nothing(BuildContext context) => Padding(
    padding: EdgeInsets.all(context.spacing.space4),
    child: Text(
      "Nothing in the catalog matches “${_query.text.trim()}”.",
      textAlign: TextAlign.center,
      style: context.theme.textTheme.bodyMedium?.copyWith(
        color: context.colors.contentSecondary,
      ),
    ),
  );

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
    },
    child: Focus(
      focusNode: _focus,
      autofocus: true,
      child: ListenableBuilder(
        listenable: _focus,
        builder: (context, _) => FadingEdges(
          child: GlidingSelection(
            child: ListView.builder(
              controller: _scroll,
              itemExtent: NavigationRowFace.height,
              itemCount: lines.length,
              itemBuilder: (context, index) => _CatalogRow(
                key: ValueKey(lines[index].key),
                line: lines[index],
                chosen: lines[index].key == _cursor,
                hasKeyboard: _focus.hasFocus,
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

/// One line of the list. The list itself has the keyboard, so a line never
/// takes it.
class _CatalogRow extends StatelessWidget {
  const _CatalogRow({
    required this.line,
    required this.chosen,
    required this.hasKeyboard,
    required this.onPressed,
    super.key,
  });

  final CatalogLine line;
  final bool chosen;
  final bool hasKeyboard;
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
      CatalogPartLine(:final part) => NavigationRowFace(
        icon: switch (part.type?.display.icon.iconValue) {
          final icon? => Icones.value(icon),
          null => const Icon(Icons.category_rounded),
        },
        label: part.name,
        selected: chosen,
        trailing: part.example is UnseenPart
            ? Icon(
                Icons.visibility_off_rounded,
                size: 16,
                color: quiet,
                semanticLabel: "Cannot be shown",
              )
            : null,
      ),
    };
    return Padding(
      padding: EdgeInsetsDirectional.only(start: line.depth * _step),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: context.shapes.mediumBorderRadius,
          border: chosen && hasKeyboard
              ? Border.all(color: context.colors.focusRing, width: 2)
              : null,
        ),
        child: ExcludeFocus(
          child: Pressable(
            radius: context.shapes.medium,
            selected: chosen,
            onPressed: onPressed,
            child: face,
          ),
        ),
      ),
    );
  }
}
