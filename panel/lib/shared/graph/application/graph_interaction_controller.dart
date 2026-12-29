import "package:typewriter_panel/typewriter_panel.dart";

/// Owns transient graph manipulation state for one mounted [Graph].
///
/// The controller creates previews during pointer interactions and converts
/// them into commit payloads on completion. It does not own canonical graph
/// data or selection. Its keyboard position map is a session baseline, reset
/// when keyboard move mode ends or the controller is disposed.
class GraphInteractionController extends ChangeNotifier
    implements ValueListenable<GraphDragSession?> {
  Set<GraphIdentifier> _movingIds = const {};
  final _hand = ValueNotifier(Offset.zero);
  var _releasedAt = Offset.zero;
  GraphResizePreview? _resize;
  final Map<GraphIdentifier, (int, int)> _keyboardPositions = {};
  GraphDragSession? _drag;
  bool _closed = false;
  bool _disposed = false;

  @override
  GraphDragSession? get value => _drag;
  ValueListenable<GraphDragSession?> get dragState => this;

  Set<GraphIdentifier> get movingIds => _movingIds;

  /// How far what moves is from its place, in scene pixels. It changes with
  /// every move of the pointer, so it does not notify those who listen to the
  /// controller.
  ValueListenable<Offset> get hand => _hand;
  Offset get moveOffset => _hand.value;

  /// How far it was when it was last let go.
  Offset get releasedAt => _releasedAt;
  GraphResizePreview? get resize => _resize;

  /// What the graph shows of the current transient state.
  GraphInteractionPreview get preview => GraphInteractionPreview(
    movingIds: _movingIds,
    moveOffset: moveOffset,
    resize: _resize,
  );

  /// The whole cells that what moves is from its place. It is what a drop
  /// commits.
  (int, int) moveDelta(double cellSize) =>
      ((moveOffset.dx / cellSize).round(), (moveOffset.dy / cellSize).round());

  /// The whole cells to go to a place where what moves covers nothing. It is
  /// where a drop puts it: the nearest free place, or right under the pointer
  /// when there is none near.
  (int, int) landing(GraphData data) {
    final wanted = moveDelta(data.cellSize);
    if (_movingIds.isEmpty) return wanted;
    GraphGridRect gridOf(GraphElement it) =>
        GraphGridRect(x: it.x, y: it.y, width: it.width, height: it.height);
    final moving = [
      for (final id in _movingIds)
        if (data.keyedElements[id] case final element? when element.takesFocus)
          gridOf(element),
    ];
    final others = [
      for (final element in data.elements)
        if (element.takesFocus && !_movingIds.contains(element.id))
          gridOf(element),
    ];
    // One element may stand inside another, but not over its edge.
    bool holds(GraphGridRect outer, GraphGridRect inner) =>
        inner.x >= outer.x &&
        inner.y >= outer.y &&
        inner.right <= outer.right &&
        inner.bottom <= outer.bottom &&
        outer != inner;
    bool free(int dx, int dy) => moving.every((card) {
      final there = card.translate(dx, dy);
      return !others.any(
        (other) =>
            there.overlaps(other) &&
            !holds(other, there) &&
            !holds(there, other),
      );
    });
    if (free(wanted.$1, wanted.$2)) return wanted;
    final near = [
      for (var dx = -4; dx <= 4; dx++)
        for (var dy = -3; dy <= 3; dy++) (dx, dy),
    ].sortedBy<num>((it) => it.$1.abs() + it.$2.abs());
    for (final (dx, dy) in near) {
      if (free(wanted.$1 + dx, wanted.$2 + dy)) {
        return (wanted.$1 + dx, wanted.$2 + dy);
      }
    }
    return wanted;
  }

  /// Starts moving [origin], selected elements, and elements contained by them.
  ///
  /// The origin must exist in [data]. The method clears the previous pointer
  /// offset and starts the movement preview.
  void beginMove({
    required GraphData data,
    required GraphIdentifier origin,
    required Set<GraphIdentifier> selectedIds,
  }) {
    if (_closed) return;
    final originElement = data.keyedElements[origin];
    if (originElement == null) return;

    final selectedElements = <GraphElement>{
      if (selectedIds.contains(origin))
        ...selectedIds.map((id) => data.keyedElements[id]).nonNulls,
      originElement,
    };
    _movingIds = {
      for (final element in data.elements)
        if (selectedElements.any(element.inside)) element.id,
    };
    _hand.value = Offset.zero;
    notifyListeners();
  }

  /// Updates the pointer displacement in scene pixels.
  void updateMove(Offset offset) {
    if (_closed || _movingIds.isEmpty) return;
    _hand.value = offset;
  }

  /// Converts the move preview to absolute grid positions and clears it.
  ///
  /// Returns no changes when no move is active.
  List<GraphMoveCommitPayload> finishMove(GraphData data) {
    if (_movingIds.isEmpty) return const [];
    final (dx, dy) = landing(data);
    final changes = _movingIds
        .map((id) {
          final element = data.keyedElements[id];
          if (element == null) return null;
          return GraphMoveCommitPayload(
            id: id,
            x: element.x + dx,
            y: element.y + dy,
          );
        })
        .nonNulls
        .toList(growable: false);
    cancelMove();
    return changes;
  }

  /// Discards the move preview without changing [GraphData].
  void cancelMove() {
    if (_movingIds.isEmpty) return;
    _letGo();
    notifyListeners();
  }

  void _letGo() {
    if (_movingIds.isNotEmpty) _releasedAt = moveOffset;
    _movingIds = const {};
    _hand.value = Offset.zero;
  }

  /// Starts a resize preview for [id] at the supplied dimensions.
  void beginResize(GraphIdentifier id, int width, int height) {
    updateResize(id, width, height);
  }

  /// Replaces the active resize preview. Callers must supply positive grid
  /// dimensions; the assertion diagnoses violations during development.
  void updateResize(GraphIdentifier id, int width, int height) {
    if (_closed) return;
    assert(width > 0 && height > 0, "Dimensions must be positive");
    final next = GraphResizePreview(id: id, width: width, height: height);
    if (_resize?.id == next.id &&
        _resize?.width == next.width &&
        _resize?.height == next.height) {
      return;
    }
    _resize = next;
    notifyListeners();
  }

  /// Converts and clears the active resize preview, if one exists.
  GraphResizeCommitPayload? finishResize() {
    final resize = _resize;
    if (resize == null) return null;
    _resize = null;
    notifyListeners();
    return GraphResizeCommitPayload(
      id: resize.id,
      width: resize.width,
      height: resize.height,
    );
  }

  /// Discards the active resize preview without emitting a commit.
  void cancelResize() {
    if (_resize == null) return;
    _resize = null;
    notifyListeners();
  }

  /// Produces absolute positions for keyboard movement of [ids].
  ///
  /// Repeated steps accumulate from the last emitted position rather than the
  /// unchanged [data] snapshot, allowing the caller to commit each step while
  /// the source snapshot catches up.
  List<GraphMoveCommitPayload> moveSelection({
    required GraphData data,
    required Set<GraphIdentifier> ids,
    required int dx,
    required int dy,
  }) {
    if (_closed) return const [];
    _keyboardPositions.removeWhere((id, _) => !ids.contains(id));
    return ids
        .map((id) {
          final element = data.keyedElements[id];
          if (element == null) return null;
          final current = _keyboardPositions[id] ?? (element.x, element.y);
          final next = (current.$1 + dx, current.$2 + dy);
          _keyboardPositions[id] = next;
          return GraphMoveCommitPayload(id: element.id, x: next.$1, y: next.$2);
        })
        .nonNulls
        .toList(growable: false);
  }

  /// Drops accumulated keyboard positions and resumes from the next snapshot.
  void resetKeyboardMovement() {
    _keyboardPositions.clear();
  }

  /// Produces absolute dimensions for keyboard resizing of [ids].
  ///
  /// Dimensions are clamped to at least one grid cell.
  List<GraphResizeCommitPayload> resizeSelection({
    required GraphData data,
    required Set<GraphIdentifier> ids,
    required int dw,
    required int dh,
  }) {
    if (_closed) return const [];
    return ids
        .map((id) => data.keyedElements[id])
        .nonNulls
        .map(
          (element) => GraphResizeCommitPayload(
            id: element.id,
            width: max(element.width + dw, 1),
            height: max(element.height + dh, 1),
          ),
        )
        .toList(growable: false);
  }

  /// Installs an active payload, retiring any replaced gesture authority.
  bool beginDrag(
    GraphDragPayload<GraphDragData> payload,
    Offset position, {
    required bool inside,
  }) {
    if (_closed || !payload.isDragging) return false;
    final previous = _drag;
    if (previous != null && !identical(previous.payload, payload)) {
      previous.payload.retire();
    }
    _letGo();
    _drag = GraphDragSession(
      payload: payload,
      globalPosition: position,
      inside: inside,
    );
    notifyListeners();
    return true;
  }

  /// Checks exact gesture identity before any movement or target callback.
  bool ownsDrag(GraphDragPayload<GraphDragData> payload) =>
      !_closed && identical(_drag?.payload, payload) && payload.isDragging;

  void updateDrag(
    GraphDragPayload<GraphDragData> payload,
    Offset position, {
    required bool inside,
  }) {
    if (!ownsDrag(payload)) return;
    final current = _drag!;
    final next = current.copyWith(globalPosition: position, inside: inside);
    if (next == current) return;
    _drag = next;
    // Nobody shows where exactly the pointer is.
    if (next.inside != current.inside) notifyListeners();
  }

  /// Rechecks the last physical pointer position after viewport layout.
  void refreshDragContainment(bool Function(Offset) contains) {
    final current = _drag;
    if (current == null) return;
    updateDrag(
      current.payload,
      current.globalPosition,
      inside: contains(current.globalPosition),
    );
  }

  void endDrag(GraphDragPayload<GraphDragData> payload) {
    if (_closed || !identical(_drag?.payload, payload)) return;
    _drag = null;
    _letGo();
    notifyListeners();
  }

  /// Blocks writes synchronously during graph removal.
  void close() {
    if (_closed) return;
    _closed = true;
    _letGo();
    _resize = null;
    _keyboardPositions.clear();
    if (_drag?.payload case final payload? when !payload.goesOn) {
      payload.retire();
    }
    _drag = null;
  }

  @override
  void addListener(VoidCallback listener) {
    if (!_closed) super.addListener(listener);
  }

  @override
  void dispose() {
    if (_disposed) return;
    close();
    notifyListeners();
    _disposed = true;
    _hand.dispose();
    super.dispose();
  }
}

/// Creates and disposes an interaction controller with the current hook.
GraphInteractionController useGraphInteractionController() {
  final controller = useMemoized(GraphInteractionController.new);
  useListenable(controller);
  useEffect(() {
    return () {
      controller.close();
      WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
      WidgetsBinding.instance.ensureVisualUpdate();
    };
  }, [controller]);
  return controller;
}
