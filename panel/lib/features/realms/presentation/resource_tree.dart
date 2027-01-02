import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "resource_tree_row.dart";

/// How the tree is measured. Every line is as high as the others, so that the
/// place of a line follows from its number alone.
@immutable
class OutlineMeasures {
  const OutlineMeasures({required this.line, required this.step});

  factory OutlineMeasures.of(
    BuildContext context, {
    required double width,
    required int deepest,
  }) {
    final touch = switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
    final base = touch ? 40.0 : 28.0;
    return OutlineMeasures(
      line: max(base, MediaQuery.textScalerOf(context).scale(20) + 8),
      // Deep trees take smaller steps, all of the tree alike, so that a name
      // keeps most of the width and no line jumps when a folder opens.
      step: deepest == 0
          ? 14
          : (width * 0.34 / deepest).clamp(6, 14).toDouble(),
    );
  }

  final double line;

  /// How far a level goes in.
  final double step;

  static const start = 6.0;

  double indent(int depth) => start + depth * step;

  /// The level under [x], for a drag that chooses between folders that end at
  /// the same place.
  int depthAt(double x) => max(0, ((x - start - step / 2) / step).round());
}

/// The folders around the first line in sight, which stay above the list while
/// their contents scroll by. [top] is how many lines are above the sight.
List<({OutlineFolder folder, double at})> keptFolders(
  List<OutlineItem> lines,
  double top, {
  int most = 4,
}) {
  final kept = <({OutlineFolder folder, double at})>[];
  if (top <= 0 || lines.isEmpty) return kept;

  bool opens(int index) =>
      index + 1 < lines.length &&
      lines[index + 1].folders.contains(lines[index]);
  int levels(int index) {
    final at = min(index, lines.length - 1);
    return lines[at].folders.length + (opens(at) ? 1 : 0);
  }

  // A deep place keeps the folders nearest to it. The next one pushes the
  // whole stack up on its way in, so that no folder jumps.
  final lowest = top + most - 1;
  final skipped = lerpDouble(
    max(0, levels(lowest.floor()) - most),
    max(0, levels(lowest.floor() + 1) - most),
    lowest - lowest.floor(),
  )!;
  for (var level = skipped.floor(); level - skipped < most; level++) {
    final place = level - skipped;
    final index = (top + place + 1e-6).floor();
    if (index >= lines.length) break;
    // A folder takes its place on top the moment its own line gets there.
    final own = lines[index].folders.length == level && opens(index);
    final folder = own
        ? lines[index] as OutlineFolder
        : lines[index].folders.elementAtOrNull(level);
    if (folder == null) break;
    // The end of a folder pushes it out.
    var end = index + 1;
    while (end < lines.length && lines[end].folders.contains(folder)) {
      end++;
    }
    kept.add((folder: folder, at: min(place, end - top - 1)));
  }
  return kept;
}

/// The members of a resource as a tree a person walks through and arranges,
/// such as the pages of a Book in their chapters.
///
/// One line holds the cursor and the whole tree is one stop for the keyboard:
/// only the lines in sight exist, also in a Book of thousands of pages.
class ResourceTree extends ConsumerStatefulWidget {
  const ResourceTree({
    required this.scope,
    required this.shape,
    required this.routed,
    super.key,
  });

  final AuthoringScope scope;
  final OutlineShape shape;

  /// The member that is open beside the tree.
  final skir.ResourceId? routed;

  @override
  ConsumerState<ResourceTree> createState() => _ResourceTreeState();
}

class _ResourceTreeState extends ConsumerState<ResourceTree>
    with TickerProviderStateMixin {
  final _scroll = ScrollController();
  final _focus = FocusNode(debugLabel: "ResourceTree");
  final _query = TextEditingController();
  final _filter = InputFieldController();
  final _menu = MenuController();
  final _list = GlobalKey();
  late final AnimationController _glide;

  /// Runs while lines come, go and make room for each other.
  late final AnimationController _shift;
  late final CurvedAnimation _shifted;
  OutlineMotion? _motion;

  /// The lines that went and are still on their way out.
  List<OutlineItem> _leaving = const [];

  /// The key of the line with the cursor.
  Object? _cursor;

  /// The key of the line that is being named.
  Object? _naming;
  bool _focused = false;

  OutlineLanding? _landing;
  GraphDragPayload<ResourceDrag>? _dragged;
  Timer? _opening;
  OutlineFolder? _waiting;
  Timer? _edge;

  RealmEditing? _editing;
  RealmEditingBinding? _binding;

  AuthoringDocument? _document;
  ResourceOutline? _outline;
  List<OutlineItem> _lines = const [];
  OutlineMeasures _measures = const OutlineMeasures(line: 28, step: 14);

  /// Whether [_lines] were found with the filter.
  bool _found = false;

  /// The keys of the lines that the highlight comes from and goes to.
  Object? _from;
  Object? _to;

  AuthoringScope get _scope => widget.scope;
  skir.ResourceId get _owner => widget.shape.owner.resource;
  bool get _filtered => _query.text.trim().isNotEmpty;
  OutlineFoldersProvider get _folders => outlineFoldersProvider(_scope, _owner);

  @override
  void initState() {
    super.initState();
    _glide = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      value: 1,
    );
    _shift = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: 1,
    )..addStatusListener(_settled);
    _shifted = CurvedAnimation(parent: _shift, curve: Curves.easeOutCubic);
    _query.addListener(_queried);
    _focus.addListener(() {
      if (mounted) setState(() => _focused = _focus.hasPrimaryFocus);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _showRouted());
  }

  /// Whether the tree could be changed when it was built.
  bool _could = false;

  void _updated() {
    if (mounted && _canMutate != _could) setState(() {});
  }

  void _attach(RealmEditing editing) {
    if (identical(editing, _editing)) return;
    _detach();
    _editing = editing..addListener(_updated);
    _binding = editing.attach(_owner);
  }

  void _detach() {
    _editing?.removeListener(_updated);
    _binding?.detach();
    _editing = null;
    _binding = null;
  }

  @override
  void didUpdateWidget(ResourceTree old) {
    super.didUpdateWidget(old);
    if (old.shape.owner != widget.shape.owner || old.scope != widget.scope) {
      _detach();
      _document = null;
      _cursor = _naming = null;
    }
    if (old.routed != widget.routed) {
      _cursor = widget.routed ?? _cursor;
      WidgetsBinding.instance.addPostFrameCallback((_) => _showRouted());
    }
  }

  @override
  void dispose() {
    _detach();
    _opening?.cancel();
    _edge?.cancel();
    _glide.dispose();
    _shifted.dispose();
    _shift.dispose();
    _scroll.dispose();
    _focus.dispose();
    _query.dispose();
    _filter.dispose();
    super.dispose();
  }

  void _queried() => setState(() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  });

  bool _isOpen(OutlineFolder folder) =>
      ref.read(_folders)[folder.path] ?? widget.shape.startsOpen;

  /// Opens what hides the routed member and brings it in sight.
  void _showRouted() {
    if (!mounted) return;
    final member = _outline?.byId[widget.routed];
    if (member == null) return;
    final hidden = [
      for (final folder in member.folders)
        if (!_isOpen(folder)) folder.path,
    ];
    if (hidden.isNotEmpty) ref.read(_folders.notifier).set(hidden, open: true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(member.id));
  }

  /// Brings the line of [key] in sight, clear of the folders kept on top.
  void _reveal(Object key) {
    if (!mounted || !_scroll.hasClients) return;
    final index = _lines.indexWhere((item) => item.key == key);
    if (index < 0) return;
    final position = _scroll.position;
    final line = _measures.line;
    final covered = min(_lines[index].depth, 4) * line;
    final least = (index + 1) * line - position.viewportDimension;
    final most = index * line - covered;
    final to = position.pixels
        .clamp(min(least, most), most)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (to == position.pixels) return;
    if (MediaQuery.disableAnimationsOf(context)) return _scroll.jumpTo(to);
    unawaited(
      _scroll.animateTo(
        to,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  OutlineItem? get _current =>
      _lines.firstWhereOrNull((item) => item.key == _cursor);

  void _goTo(OutlineItem item) {
    setState(() => _cursor = item.key);
    _reveal(item.key);
  }

  void _setOpen(OutlineFolder folder, {required bool open}) {
    if (_filtered) return;
    ref.read(_folders.notifier).set([folder.path], open: open);
  }

  void _activate(OutlineItem item) {
    setState(() => _cursor = item.key);
    switch (item) {
      case OutlineFolder():
        _setOpen(item, open: !_isOpen(item));
      case OutlineMember(:final id) when _isShownAndSelected(id):
        ref.read(selectionProvider.notifier).selectOrRelease(_idOf(item));
      case OutlineMember():
        unawaited(
          ref.read(realmSurfaceNavigationProvider).open(_scope, item.id),
        );
    }
  }

  /// Whether going to [id] would change nothing.
  bool _isShownAndSelected(skir.ResourceId id) =>
      ref.read(routedResourceIdProvider) == id &&
      ref.read(selectionProvider).singleOrNull ==
          AuthoringResourceIdentifier.inScope(_scope, id);

  void _press(OutlineItem item) {
    _focus.requestFocus();
    final picks =
        HeldCommands.selectRange.isHeld || HeldCommands.selectOne.isHeld;
    if (!picks) return _activate(item);
    setState(() => _cursor = item.key);
    final selection = ref.read(selectionProvider.notifier);
    switch (item) {
      case OutlineMember():
        selection.press(_idOf(item), order: _order);
      case OutlineFolder():
        final ids = item.members.map(_idOf).toList();
        final selected = ref.read(selectionProvider);
        ids.every(selected.contains)
            ? selection.unselectAll(ids)
            : selection.selectAll({...selected, ...ids}.toList());
    }
  }

  AuthoringResourceIdentifier _idOf(OutlineMember member) =>
      AuthoringResourceIdentifier.inScope(_scope, member.id);

  List<SelectableIdentifier> get _order => [
    for (final member in _lines.whereType<OutlineMember>()) _idOf(member),
  ];

  /// What a command on [item] is about: the selection when [item] is part of
  /// it, and [item] itself otherwise.
  List<OutlineItem> _targets(OutlineItem item) {
    final outline = _outline;
    if (outline == null) return const [];
    final selected = _selected(ref.read(selectionProvider));
    if (selected.length < 2 ||
        !item.members.every((it) => selected.contains(it.id))) {
      return [item];
    }
    return outline.outermost([
      for (final line in outline.lines((_) => true))
        if (line.members.every((member) => selected.contains(member.id))) line,
    ]);
  }

  Set<skir.ResourceId> _selected(List<SelectableIdentifier> selection) => {
    for (final id in selection.whereType<AuthoringResourceIdentifier>())
      if (_outline?.byId.containsKey(id.resourceId) ?? false) id.resourceId,
  };

  bool get _canMutate => mounted && !(_binding?.blocked ?? true);

  String? get _folderField =>
      switch (widget.shape.folder.segments.firstOrNull) {
        skir.PathSegment_fieldWrapper(:final value) => value.name,
        _ => null,
      };

  void _change(OutlineChange? change, String label) {
    final outline = _outline;
    if (change == null || outline == null) return;
    ref
        .read(realmEditingProvider(_scope))
        .arrange(outline, change, label: label)
        .report(context);
  }

  void _move(List<OutlineItem> items, OutlineSpot spot) {
    final change = _outline?.move(items, spot);
    if (change == null) return;
    _change(
      change,
      items.length == 1 ? "Move ${items.single.name}" : "Move pages",
    );
    if (spot.folder.isNotEmpty) {
      ref.read(_folders.notifier).set([spot.folder], open: true);
    }
  }

  /// Moves the line of the cursor past the one beside it in its folder.
  void _step(int by) {
    final item = _current;
    if (item == null || _filtered || !_canMutate) return;
    final siblings = item.parent!.items;
    final at = siblings.indexOf(item) + by;
    if (at < 0 || at >= siblings.length) return;
    final before = by < 0 ? siblings[at] : siblings.elementAtOrNull(at + 1);
    _move([item], OutlineSpot(item.parent!.path, before: before));
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(item.key));
  }

  void _rename(OutlineItem item, String name) {
    setState(() => _naming = null);
    _focus.requestFocus();
    final wanted = name.trim();
    if (wanted.isEmpty || wanted == item.written) return;
    switch (item) {
      case OutlineMember():
        ref
            .read(realmEditingProvider(_scope))
            .renameResource(item.id, wanted)
            .report(context);
      case OutlineFolder():
        final change = _outline?.rename(item, wanted);
        if (change == null) return;
        final path = joinOutlinePath([item.parent!.path, wanted]);
        ref.read(_folders.notifier).renamed(item.path, path);
        _cursor = path;
        _change(change, "Rename ${item.name}");
    }
  }

  void _startNaming(OutlineItem item) {
    if (!_canMutate) return;
    setState(() {
      _cursor = item.key;
      _naming = item.key;
    });
    _reveal(item.key);
  }

  /// Makes a page in the folder of the cursor, or in [folder].
  void _create([OutlineFolder? folder]) {
    final field = ref
        .read(resourceCreationFieldsProvider(_scope, _owner))
        .firstWhereOrNull((it) => it.owner == widget.shape.owner);
    if (field == null) return;
    final into =
        folder ??
        switch (_current) {
          final OutlineFolder item => item,
          final item => item?.parent,
        };
    unawaited(
      ref.createSelectedResource(
        context: context,
        aim: CreationAim(
          type: field.type,
          owner: field.owner,
          supplied: [
            if (_folderField case final name?
                when into != null && into.path.isNotEmpty)
              skir.FieldValue(
                name: name,
                value: skir.DataValue.wrapStringValue(into.path),
              ),
          ],
        ),
      ),
    );
  }

  /// Runs [duplication] and goes on with the copy, which it selects.
  Future<void> _duplicate(ShortcutableOperation duplication) async {
    final known = {...?_outline?.byId.keys};
    await duplication.executeOn(ref);
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final copy = _lines.firstWhereOrNull(
        (item) => item is OutlineMember && !known.contains(item.id),
      );
      if (copy == null) return;
      _goTo(copy);
      _focus.requestFocus();
    });
  }

  List<SelectionOperation> _operationsOn(OutlineItem item) =>
      resourceSelectionOperationsFor(ref, _scope, [
        for (final target in _targets(item))
          for (final member in target.members) member.id,
      ]);

  /// Runs [deletion] and offers to take it back.
  Future<void> _delete(OutlineItem item, ShortcutableOperation deletion) async {
    final targets = _targets(item);
    final gone = [for (final target in targets) ...target.members];
    final next = _lines
        .skip(_lines.indexOf(item) + 1)
        .firstWhereOrNull((line) => !line.members.any(gone.contains));
    final notices = Teller.of(context);
    // The tree may be gone when a person takes it back.
    final container = ProviderScope.containerOf(context, listen: false);
    final scope = _scope;
    await deletion.executeOn(ref);
    if (!mounted) return;
    final document = ref.read(workingAuthoringDocumentProvider(_scope)).value;
    if (document == null ||
        gone.any((member) => document.entry(member.id) != null)) {
      return;
    }
    setState(() => _cursor = next?.key);
    _focus.requestFocus();
    if (gone.any((member) => member.id == widget.routed)) {
      unawaited(ref.read(realmSurfaceNavigationProvider).open(_scope, _owner));
    }
    Future<void> bringBack() async {
      try {
        final refused = await container
            .read(realmUndoProvider(scope))
            .takeBackDeletion({for (final member in gone) member.id});
        if (refused != null) notices.problem(refused);
      } on Object catch (error) {
        debugPrint("Undoing a deletion failed: ${error.runtimeType}");
        notices.problem(
          "The Realm did not answer, so it is not sure that this came back. "
          "Check your connection and look at the pages again.",
        );
      }
    }

    notices.done(
      targets.length == 1
          ? "Deleted ${targets.single.name}"
          : "Deleted ${targets.length} things",
      undo: () => unawaited(bringBack()),
    );
  }

  void _closeAll() {
    final outline = _outline;
    if (outline == null) return;
    final around = {
      ...?outline.byId[widget.routed]?.folders.map((folder) => folder.path),
    };
    ref.read(_folders.notifier).set([
      for (final path in outline.byPath.keys)
        if (path.isNotEmpty && !around.contains(path)) path,
    ], open: false);
  }

  Future<void> _chooseFolder(OutlineItem item) async {
    final outline = _outline;
    final box = _list.currentContext?.findRenderObject();
    if (outline == null || box is! RenderBox || !_canMutate) return;
    final items = _targets(item);
    final index = max(0, _lines.indexOf(item));
    final y =
        (index + 1) * _measures.line -
        (_scroll.hasClients ? _scroll.offset : 0.0);
    final folder = await showFolderChooser(
      context,
      box.localToGlobal(Offset(_measures.indent(item.depth), y)),
      outline: outline,
      moving: items,
    );
    if (folder != null && mounted) _move(items, OutlineSpot(folder));
  }

  void _openMenu(OutlineItem item, Offset at, {bool keyboard = false}) {
    setState(() => _cursor = item.key);
    _focus.requestFocus();
    // The entries belong to the line, which only takes the cursor now.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      keyboard
          ? ContextMenuRegion.openWithKeyboard(_menu, position: at)
          : _menu.open(position: at);
    });
  }

  void _walk(TraversalDirection direction) {
    final item = _current;
    final at = item == null ? -1 : _lines.indexOf(item);
    switch (direction) {
      case TraversalDirection.down when at + 1 < _lines.length:
        _goTo(_lines[at + 1]);
      case TraversalDirection.up when at > 0:
        _goTo(_lines[at - 1]);
      case TraversalDirection.right
          when item is OutlineFolder && !_filtered && !_isOpen(item):
        _setOpen(item, open: true);
      case TraversalDirection.right when item is OutlineFolder:
        if (at + 1 < _lines.length) _goTo(_lines[at + 1]);
      case TraversalDirection.left
          when item is OutlineFolder && !_filtered && _isOpen(item):
        _setOpen(item, open: false);
      case TraversalDirection.left when (item?.depth ?? 0) > 0:
        _goTo(item!.parent!);
      default:
        _focus.focusInDirection(direction);
    }
  }

  void _extend(TraversalDirection direction) {
    final from = _current;
    final selection = ref.read(selectionProvider.notifier);
    if (from is OutlineMember && ref.read(selectionProvider).isEmpty) {
      selection.select(_idOf(from));
    }
    final at = from == null ? -1 : _lines.indexOf(from);
    final next = switch (direction) {
      TraversalDirection.down => _lines.skip(at + 1),
      TraversalDirection.up => _lines.take(max(0, at)).toList().reversed,
      _ => const <OutlineItem>[],
    }.whereType<OutlineMember>().firstOrNull;
    if (next == null) return;
    _goTo(next);
    selection.reach(_idOf(next), order: _order);
  }

  // Dragging.

  List<OutlineItem> _itemsOf(ResourceDrag drag) {
    final outline = _outline;
    if (outline == null || drag.scope != _scope) return const [];
    if (drag.group case final group?) {
      final folder = outline.byPath[group.path];
      return folder == null || folder.path.isEmpty ? const [] : [folder];
    }
    return outline.outermost(
      drag.subjects.map((id) => outline.byId[id]).nonNulls,
    );
  }

  bool _takes(GraphDragPayload<ResourceDrag>? offered) =>
      offered != null &&
      offered.canHover &&
      _canMutate &&
      _itemsOf(offered.value).isNotEmpty;

  void _hover(GraphDragPayload<ResourceDrag> offered, Offset global) {
    final box = _list.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    final at = box.globalToLocal(global);
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    final landing = OutlineLanding.at(
      _lines,
      y: (at.dy + offset) / _measures.line,
      depth: _measures.depthAt(at.dx),
      filtered: _filtered,
    );
    final useful =
        landing != null &&
        _outline?.move(_itemsOf(offered.value), landing.spot) != null;
    _openWhileWaiting(landing?.into);
    _scrollAtEdge(at.dy, box.size.height);
    final shown = useful ? landing : null;
    if (shown != _landing) setState(() => _landing = shown);
  }

  /// A closed folder opens for a drag that stays on it.
  void _openWhileWaiting(OutlineFolder? folder) {
    if (_waiting?.path == folder?.path) return;
    _opening?.cancel();
    _waiting = folder;
    if (folder == null || _filtered || _isOpen(folder)) return;
    _opening = Timer(const Duration(milliseconds: 600), () {
      if (mounted) _setOpen(folder, open: true);
    });
  }

  void _scrollAtEdge(double y, double height) {
    const edge = 36.0;
    final speed = y < edge
        ? (y - edge) / edge
        : y > height - edge
        ? (y - height + edge) / edge
        : 0.0;
    if (speed == 0) {
      _edge?.cancel();
      _edge = null;
      return;
    }
    _edge?.cancel();
    _edge = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final to = (position.pixels + speed.clamp(-1.5, 1.5) * 10).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (to == position.pixels) return;
      _scroll.jumpTo(to);
      final dragged = _dragged;
      if (dragged?.pointer case final pointer? when dragged!.canHover) {
        _hover(dragged, pointer);
      }
    });
  }

  void _endHover() {
    _opening?.cancel();
    _edge?.cancel();
    _edge = _waiting = null;
    _dragged = null;
    if (mounted) setState(() => _landing = null);
  }

  void _drop(GraphDragPayload<ResourceDrag> offered) {
    if (offered.pointer case final at?) _hover(offered, at);
    final landing = _landing;
    final items = _itemsOf(offered.value);
    _endHover();
    if (landing == null || !offered.claim()) return;
    _move(items, landing.spot);
  }

  /// Shows [lines] from now on, on their way from where they were.
  void _show(List<OutlineItem> lines) {
    final before = _lines;
    final filters = _found || _filtered;
    _lines = lines;
    _found = _filtered;
    if (identical(before, lines)) return;
    final position = _scroll.hasClients ? _scroll.position : null;
    if (filters ||
        position == null ||
        !position.hasContentDimensions ||
        MediaQuery.disableAnimationsOf(context)) {
      _motion = null;
      _leaving = const [];
      return;
    }
    final line = _measures.line;
    final sight = position.viewportDimension / line;
    final top = position.pixels / line;
    final keys = [for (final item in before) item.key];
    final now = [for (final item in lines) item.key];
    if (listEquals(keys, now)) return;
    final motion = OutlineMotion.between(
      before: keys,
      after: now,
      topBefore: top,
      topAfter: top.clamp(0, max(0, now.length - sight)).toDouble(),
      sight: sight,
      interrupted: _motion,
      at: _shifted.value,
    );
    _motion = motion;
    final leaving = {...?motion?.leaving};
    _leaving = [
      for (final item in before)
        if (leaving.contains(item.key)) item,
    ];
    if (motion != null) unawaited(_shift.forward(from: 0));
  }

  void _settled(AnimationStatus status) {
    if (!status.isCompleted || !mounted) return;
    setState(() {
      _motion = null;
      _leaving = const [];
    });
  }

  /// Sends the highlight on its way when another member is open.
  void _aim() {
    if (widget.routed == _to) return;
    _from = _to;
    _to = widget.routed;
    final shown = [
      for (final item in _lines)
        if (item.key == _from || item.key == _to) item,
    ];
    final glides =
        shown.length == 2 && !MediaQuery.disableAnimationsOf(context);
    glides ? unawaited(_glide.forward(from: 0)) : _glide.value = 1;
  }

  /// Where the line of [key] is and how visible, in lines from the first one.
  ({double at, double opacity})? _placeOf(Object? key) {
    if (key == null) return null;
    final motion = _motion;
    final progress = _shifted.value;
    if (motion != null && motion.leaving.contains(key)) {
      final top = _scroll.offset / _measures.line;
      return (
        at: top + motion.leavesAt(key, progress),
        opacity: motion.leavesWith(key, progress),
      );
    }
    final index = _lines.indexWhere((item) => item.key == key);
    if (index < 0) return null;
    return (
      at: index + (motion?.shiftOf(key, progress) ?? 0),
      opacity: motion?.opacityOf(key, progress) ?? 1,
    );
  }

  @override
  Widget build(BuildContext context) {
    final document = ref.watchDocument(_scope).value;
    if (document == null) return const SizedBox.shrink();
    _attach(ref.watch(realmEditingProvider(_scope)));
    if (!identical(document, _document)) {
      _document = document;
      _outline = ResourceOutline.of(document, widget.shape);
    }
    final outline = _outline!;
    _could = _canMutate;
    ref.watch(_folders);
    _show(_filtered ? outline.found(_query.text) : outline.lines(_isOpen));
    _aim();
    final selected = _selected(ref.watch(selectionProvider));
    final marks = _OutlineMarks.of(ref, _scope, outline);

    return ManagedActionSet(
      shortcuts: [
        ActionShortcut(
          command: OutlineCommands.filter,
          priority: 1,
          onInvoke: (_) => _filter.beginInteraction(),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _OutlineFilter(
            query: _query,
            field: _filter,
            onLeave: () {
              if (_lines.isNotEmpty) {
                _cursor = _lines
                    .firstWhereOrNull((item) => item is OutlineMember)
                    ?.key;
              }
              _focus.requestFocus();
            },
          ),
          SizedBox(height: context.spacing.space1),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _measures = OutlineMeasures.of(
                  context,
                  width: constraints.maxWidth,
                  deepest: outline.deepest,
                );
                if (_lines.isEmpty) {
                  return _OutlineNothing(
                    query: _query.text.trim(),
                    onClear: _query.clear,
                  );
                }
                return _buildList(context, outline, selected, marks);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildList(
    BuildContext context,
    ResourceOutline outline,
    Set<skir.ResourceId> selected,
    _OutlineMarks marks,
  ) {
    final current = _current;
    final canMutate = _canMutate;
    // Worked out once, since a chapter can hold hundreds of pages.
    final operations = current == null
        ? const <SelectionOperation>[]
        : _operationsOn(current);

    Widget line(OutlineItem item, {bool kept = false}) {
      final members = item.members;
      final open = item is OutlineFolder && (_filtered || _isOpen(item));
      return _OutlineLine(
        key: ValueKey((kept, item.key)),
        item: item,
        measures: _measures,
        words: outlineWords(_query.text),
        look: _LineLook(
          open: open,
          routed: item.key == widget.routed,
          selected:
              selected.isNotEmpty &&
              members.every((member) => selected.contains(member.id)) &&
              (selected.length > 1 || item.key != widget.routed),
          cursor: (_focused || _naming == item.key) && item.key == _cursor,
          takes: _landing?.into?.key == item.key,
          // An open folder shows its own lines, which tell it themselves.
          mark: item is OutlineFolder && open
              ? _OutlineMark.none
              : marks.of(members),
        ),
        actions: _LineActions(
          onPressed: () => kept ? _goTo(item) : _press(item),
          onMenu: (global) {
            final box = _list.currentContext!.findRenderObject()! as RenderBox;
            _openMenu(item, box.globalToLocal(global));
          },
          onCreate: item is OutlineFolder && canMutate
              ? () => _create(item)
              : null,
          onNamed: (name) => _rename(item, name),
        ),
        drag: _LineDrag(
          scope: _scope,
          folderField: widget.shape.folder,
          accepts: (drag) => _itemsOf(drag).isEmpty,
          takes: canMutate && !kept && _naming != item.key
              ? _dragOf(item)
              : null,
        ),
        naming: !kept && _naming == item.key,
      );
    }

    final motion = _motion;
    final list = CustomPaint(
      painter: _OutlinePainter(
        scroll: _scroll,
        glide: _glide,
        shifted: _shifted,
        from: () => _placeOf(_from),
        to: () => _placeOf(_to),
        line: _measures.line,
        color: GlidingSelection.colorOf(context),
        radius: context.shapes.medium,
      ),
      child: ListView.builder(
        key: _list,
        controller: _scroll,
        primary: false,
        padding: EdgeInsets.zero,
        itemExtent: _measures.line,
        itemCount: _lines.length,
        itemBuilder: (context, index) {
          final item = _lines[index];
          return _LineOnItsWay(
            progress: _shifted,
            place: motion == null
                ? null
                : (progress) => (
                    shift: motion.shiftOf(item.key, progress) * _measures.line,
                    opacity: motion.opacityOf(item.key, progress),
                  ),
            child: line(item),
          );
        },
      ),
    );
    final leaving = [
      if (motion != null)
        for (final item in _leaving)
          Positioned(
            key: ValueKey(("leaving", item.key)),
            top: 0,
            left: 0,
            right: 0,
            height: _measures.line,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: _LineOnItsWay(
                  progress: _shifted,
                  place: (progress) => (
                    shift: motion.leavesAt(item.key, progress) * _measures.line,
                    opacity: motion.leavesWith(item.key, progress),
                  ),
                  child: line(item),
                ),
              ),
            ),
          ),
    ];

    return ContextMenuRegion(
      controller: _menu,
      enableGestures: false,
      items: current == null
          ? const [MenuItem(label: "Nothing chosen")]
          : _menuFor(current, operations, canMutate: canMutate),
      child: Actions(
        actions: {
          DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
            onInvoke: (intent) {
              _walk(intent.direction);
              return null;
            },
          ),
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              if (_current case final item?) _activate(item);
              return null;
            },
          ),
        },
        child: ManagedActionSet(
          // Letters and Backspace belong to the name while somebody writes it.
          shortcuts: _naming == null
              ? _shortcuts(current, operations, canMutate: canMutate)
              : const [],
          child: SelectionOrder(
            groups: [_order],
            child: Focus(
              focusNode: _focus,
              onFocusChange: (on) {
                if (on && _current == null) {
                  setState(() => _cursor = widget.routed ?? _lines.first.key);
                }
              },
              child: DragTarget<GraphDragPayload<ResourceDrag>>(
                onWillAcceptWithDetails: (details) => _takes(details.data),
                onMove: (details) {
                  final offered = details.data;
                  if (!_takes(offered)) return;
                  _dragged = offered;
                  // The source tells where the pointer is right after this.
                  scheduleMicrotask(() {
                    if (!mounted || !identical(_dragged, offered)) return;
                    if (offered.pointer case final at?) _hover(offered, at);
                  });
                },
                onLeave: (_) => _endHover(),
                onAcceptWithDetails: (details) => _drop(details.data),
                builder: (context, _, _) => ReadWhileHolding(
                  whole: true,
                  child: ClipRect(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        list,
                        ...leaving,
                        IgnorePointer(
                          child: _LandingLine(
                            scroll: _scroll,
                            landing: _landing,
                            measures: _measures,
                          ),
                        ),
                        ListenableBuilder(
                          listenable: _scroll,
                          builder: (context, _) => _KeptFolders(
                            folders: _scroll.hasClients
                                ? keptFolders(
                                    _lines,
                                    _scroll.offset / _measures.line,
                                  )
                                : const [],
                            line: _measures.line,
                            builder: (folder) => line(folder, kept: true),
                          ),
                        ),
                      ],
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

  List<ActionShortcut> _shortcuts(
    OutlineItem? current,
    List<SelectionOperation> operations, {
    required bool canMutate,
  }) => [
    ActionShortcut.direction(
      command: ItemCommands.extendSelection,
      priority: 1,
      show: false,
      onDirection: (_, direction) => _extend(direction),
    ),
    ActionShortcut(
      command: OutlineCommands.closeAll,
      priority: 1,
      show: false,
      onInvoke: (_) => _closeAll(),
    ),
    if (current != null)
      ActionShortcut(
        command: ItemCommands.openMenu,
        priority: 1,
        show: false,
        onInvoke: (_) => _openMenu(
          current,
          Offset(
            _measures.indent(current.depth),
            (_lines.indexOf(current) + 1) * _measures.line - _scroll.offset,
          ),
          keyboard: true,
        ),
      ),
    if (current != null && canMutate) ...[
      if (operations.answering(ItemCommands.duplicate) case final copies?)
        ActionShortcut(
          command: ItemCommands.duplicate,
          priority: 20,
          onInvoke: (_) => unawaited(_duplicate(copies)),
        ),
      if (operations.answering(ItemCommands.delete) case final deletion?)
        ActionShortcut(
          command: ItemCommands.delete,
          label: deletion.name,
          priority: 20,
          hold: deletion.hold,
          destructive: true,
          onInvoke: (_) => unawaited(_delete(current, deletion)),
        ),
      ActionShortcut(
        command: OutlineCommands.rename,
        priority: 1,
        onInvoke: (_) => _startNaming(current),
      ),
      ActionShortcut(
        command: OutlineCommands.moveTo,
        priority: 1,
        onInvoke: (_) => _chooseFolder(current),
      ),
      ActionShortcut(
        command: FieldCommands.moveEarlier,
        priority: 1,
        show: false,
        onInvoke: (_) => _step(-1),
      ),
      ActionShortcut(
        command: FieldCommands.moveLater,
        priority: 1,
        show: false,
        onInvoke: (_) => _step(1),
      ),
    ],
    if (canMutate)
      ActionShortcut(
        command: ItemCommands.create,
        priority: 1,
        onInvoke: (_) => _create(),
      ),
  ];

  List<MenuItem> _menuFor(
    OutlineItem item,
    List<SelectionOperation> operations, {
    required bool canMutate,
  }) {
    final targets = _targets(item);
    final deletion = canMutate
        ? operations.answering(ItemCommands.delete)
        : null;
    return [
      if (canMutate) ...[
        if (targets.length == 1)
          MenuItem(
            label: "Rename",
            icon: const Icon(Icons.edit_outlined),
            command: OutlineCommands.rename,
            onPressed: () => _startNaming(item),
          ),
        MenuItem(
          label: "Move to a chapter",
          icon: const Icon(Icons.drive_file_move_outlined),
          command: OutlineCommands.moveTo,
          onPressed: () => unawaited(_chooseFolder(item)),
        ),
        if (item is OutlineFolder)
          MenuItem(
            label: "New page here",
            icon: const Icon(Icons.add_rounded),
            command: ItemCommands.create,
            onPressed: () => _create(item),
          ),
        const MenuItem.divider(),
      ],
      ...selectionOperationMenuItems(
        operations.where(
          (operation) =>
              deletion == null ||
              operation is! ShortcutableOperation ||
              operation.command != ItemCommands.delete,
        ),
        ref,
      ),
      if (deletion != null) ...[
        const MenuItem.divider(),
        MenuItem(
          label: deletion.name,
          icon: const Icon(Icons.delete_outline_rounded),
          color: context.colors.contentDanger,
          command: ItemCommands.delete,
          hold: deletion.hold,
          onPressed: () => unawaited(_delete(item, deletion)),
        ),
      ],
    ];
  }

  ResourceDrag? _dragOf(OutlineItem item) => switch (item) {
    OutlineMember() => ResourceDrag.forSelection(
      primary: _idOf(item),
      selection: ref.read(selectionProvider),
    ),
    OutlineFolder() => ResourceDrag(
      scope: _scope,
      primary: _idOf(item.members.first),
      subjects: [for (final member in item.members) member.id],
      group: DraggedGroup(field: widget.shape.folder, path: item.path),
    ),
  };
}

extension on List<SelectionOperation> {
  /// The catalog's own way to do [command].
  ShortcutableOperation? answering(Command command) =>
      whereType<ShortcutableOperation>().firstWhereOrNull(
        (it) => it.command == command,
      );
}
