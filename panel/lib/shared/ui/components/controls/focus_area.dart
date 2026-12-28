import "package:typewriter_panel/typewriter_panel.dart";

/// A part of the screen that holds other controls, which the keyboard moves
/// over as one and can go into.
///
/// It works like a [FocusBlock], but what is inside has the keyboard itself.
/// Areas go inside each other as deep as needed. Everything directly in the
/// same area is one level, on which an area is a single thing, whatever is in
/// it. What is in no area is a level too.
///
/// * A direction key goes to what lies that way on the same level, see
///   [nearestInDirection]. With nothing there, the area around it moves on
///   instead, and then the one around that. With nothing on any level the
///   keyboard stays. A move ends on an area, never on something in it.
/// * Enter goes one level in, to what a person used there last or else to the
///   first thing. Only Enter remembers.
/// * Escape goes one level out, to the area itself. Tab stays on the level.
///
/// So the same place and the same direction always end at the same place,
/// however a person got there. [moveFocusActions] make the moves.
///
/// The ring of the area a person is in glows, while the ones around it stay
/// faint.
class FocusArea extends HookConsumerWidget {
  const FocusArea({
    required this.child,
    this.enabled = true,
    this.autofocus = false,
    this.radius = 10,
    super.key,
  });

  final Widget child;
  final bool enabled;

  /// Whether the keyboard stands on it when it appears.
  final bool autofocus;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final node = useMemoized(_AreaNode.new);
    useEffect(() => node.dispose, [node]);
    final standing = useState(false);
    final inside = useState(false);
    final deeper = useState(false);
    useEffect(() {
      void moved() {
        if (!context.mounted) return;
        // What the keyboard was on is gone, and nothing else here had it.
        if (node.inside.hasPrimaryFocus) node.requestFocus();
        standing.value = node.hasPrimaryFocus;
        inside.value = node.inside.hasFocus;
        final now = primaryFocus;
        deeper.value =
            node.inside.hasFocus &&
            now != node.inside &&
            now?.enclosingScope != node.inside;
      }

      FocusManager.instance.addListener(moved);
      return () => FocusManager.instance.removeListener(moved);
    }, [node]);

    return Actions(
      actions: {
        if (standing.value)
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              node.enter();
              return null;
            },
          ),
        if (inside.value)
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              node.requestFocus();
              return null;
            },
          ),
      },
      child: ManagedActionSet(
        shortcuts: [
          if (standing.value && enabled)
            const ActionShortcut(
              command: ItemCommands.activate,
              label: "Go inside",
              priority: 100,
            ),
        ],
        child: Focus(
          focusNode: node,
          canRequestFocus: enabled,
          autofocus: autofocus,
          child: BlockRing(
            focus: inside.value
                ? BlockFocus.inside
                : standing.value
                ? BlockFocus.standing
                : BlockFocus.away,
            faint: deeper.value,
            radius: radius,
            child: FocusScope.withExternalFocusNode(
              focusScopeNode: node.inside,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Moves the keyboard over areas, and over everything else as Flutter does.
/// The panel has these around everything.
Map<Type, Action<Intent>> get moveFocusActions => {
  DirectionalFocusIntent: _MoveAction(),
  NextFocusIntent: _NextAction(),
  PreviousFocusIntent: _PreviousAction(),
};

/// Moves the keyboard in a direction, as [FocusArea] describes.
///
/// Where nothing is in an area or beside one, it leaves the move to the policy
/// of the [FocusTraversalGroup] there.
class _MoveAction extends Action<DirectionalFocusIntent> {
  @override
  void invoke(DirectionalFocusIntent intent) {
    final from = primaryFocus;
    final scope = from?.enclosingScope;
    if (from == null || scope == null) return;
    if (from is FocusScopeNode ||
        scope is! _InsideNode && !_levelIn(scope).any(_isArea)) {
      _AreaNode.whileClosed(() => from.focusInDirection(intent.direction));
      return;
    }
    FocusNode? place = from;
    while (place != null) {
      final level = place.enclosingScope;
      if (level == null) return;
      final next = _next(place, level, intent.direction);
      if (next != null) {
        _focusInSight(next);
        return;
      }
      // Any other scope, such as a popup, keeps the keyboard in it.
      place = level is _InsideNode ? level.area : null;
    }
  }

  static bool _isArea(FocusNode node) => node is _AreaNode;

  static FocusNode? _next(
    FocusNode from,
    FocusScopeNode level,
    TraversalDirection direction,
  ) {
    final lists = _listsAround(from).toSet();
    final boxes = <FocusNode, Rect>{};
    for (final node in _levelIn(level)) {
      if (node == from) continue;
      var box = node.rect;
      // What another list scrolled out of sight lies nowhere for a person.
      for (final list in _listsAround(node)) {
        if (!lists.contains(list)) box = box.intersect(_boxOf(list));
      }
      if (box.width > 0 && box.height > 0) boxes[node] = box;
    }

    // A list goes on past its edge, over what is drawn after it.
    final axis = switch (direction) {
      TraversalDirection.up || TraversalDirection.down => Axis.vertical,
      TraversalDirection.left || TraversalDirection.right => Axis.horizontal,
    };
    var start = from.rect;
    for (final list in lists) {
      if (axisDirectionToAxis(list.axisDirection) == axis) {
        final next = nearestInDirection(start, {
          for (final MapEntry(key: node, value: box) in boxes.entries)
            if (_listsAround(node).contains(list)) node: box,
        }, direction);
        if (next != null) return next;
      }
      // Seen from outside a list, someone is where the list shows them.
      final shown = start.intersect(_boxOf(list));
      start = shown.width > 0 && shown.height > 0 ? shown : _boxOf(list);
    }
    return nearestInDirection(start, boxes, direction);
  }

  /// The scrollables [node] is in, from the inside out.
  static Iterable<ScrollableState> _listsAround(FocusNode node) sync* {
    var list = node.context?.findAncestorStateOfType<ScrollableState>();
    while (list != null) {
      yield list;
      list = list.context.findAncestorStateOfType<ScrollableState>();
    }
  }

  static Rect _boxOf(ScrollableState list) {
    final box = list.context.findRenderObject()! as RenderBox;
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }
}

class _NextAction extends NextFocusAction {
  @override
  bool invoke(NextFocusIntent intent) =>
      _AreaNode.whileClosed(() => super.invoke(intent));
}

class _PreviousAction extends PreviousFocusAction {
  @override
  bool invoke(PreviousFocusIntent intent) =>
      _AreaNode.whileClosed(() => super.invoke(intent));
}

/// What the keyboard can be on directly in [scope], in the order of the tree.
/// An area counts, but nothing in it does.
Iterable<FocusNode> _levelIn(FocusNode scope) sync* {
  for (final node in scope.children) {
    if (node is! FocusScopeNode &&
        node.canRequestFocus &&
        !node.skipTraversal &&
        node.context != null) {
      yield node;
    }
    if (node is! _AreaNode &&
        node.descendantsAreFocusable &&
        node.descendantsAreTraversable) {
      yield* _levelIn(node);
    }
  }
}

/// Goes to [node] and keeps it in the middle of its list where that is possible,
/// so a person sees what comes before and after it.
void _focusInSight(FocusNode node) {
  node.requestFocus();
  final context = node.context!;
  final thing = context.findRenderObject()!;
  var nearest = true;
  var list = Scrollable.maybeOf(context);
  while (list != null) {
    final position = list.position;
    final along = position.axis == Axis.vertical
        ? thing.semanticBounds.height
        : thing.semanticBounds.width;
    // What does not fit begins at the start, and the lists around the nearest
    // one only move when they have to.
    final fits = along < position.viewportDimension;
    unawaited(
      position.ensureVisible(
        thing,
        alignment: nearest && fits ? 0.5 : 0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        alignmentPolicy: nearest && fits
            ? ScrollPositionAlignmentPolicy.explicit
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ),
    );
    nearest = false;
    list = Scrollable.maybeOf(list.context);
  }
}

/// The place of a whole [FocusArea] on the level around it.
class _AreaNode extends FocusNode {
  _AreaNode() : super(debugLabel: "Focus area");

  late final inside = _InsideNode(this);
  static var _closed = false;

  /// Lets Flutter look for a place in [search] without looking into areas the
  /// keyboard is not in.
  ///
  /// An area may not stay closed for longer. A [Focus] that rebuilds in a part
  /// that cannot be reached copies that onto its own node, and could then never
  /// be reached again.
  static T whileClosed<T>(T Function() search) {
    _closed = true;
    try {
      return search();
    } finally {
      _closed = false;
    }
  }

  @override
  bool get descendantsAreTraversable => !_closed || inside.hasFocus;

  /// Goes one level in. Does nothing when nothing in it takes the keyboard.
  void enter() {
    var last = inside.focusedChild;
    while (last is FocusScopeNode) {
      last = last is _InsideNode ? last.area : last.focusedChild;
    }
    final level = _levelIn(inside).toList();
    final target = level.contains(last)
        ? last
        : ReadingOrderTraversalPolicy()
              .sortDescendants(level, this)
              .firstOrNull;
    if (target == null) return;
    _focusInSight(target);
  }

  @override
  void dispose() {
    inside.dispose();
    super.dispose();
  }
}

/// The level in a [FocusArea].
class _InsideNode extends FocusScopeNode {
  _InsideNode(this.area) : super(debugLabel: "Inside a focus area");

  final _AreaNode area;
}
