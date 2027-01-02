import "package:typewriter_panel/typewriter_panel.dart";

/// Associates a widget subtree with its selectable identifier.
///
/// The scope is a focus lookup boundary, not selection state. It lets graph
/// navigation and other consumers map Flutter's primary focus back to an item
/// without making focus imply that the item is selected.
class SelectableScope extends HookWidget {
  const SelectableScope({required this.id, required this.child, super.key});

  final SelectableIdentifier id;
  final Widget child;

  /// Returns the identifier under Flutter's primary focus, if any.
  ///
  /// Identity belongs to the focus tree, so this remains safe during widget
  /// removal and layout. It returns null outside a [SelectableScope].
  static SelectableIdentifier? primaryFocusedId() {
    for (
      var node = FocusManager.instance.primaryFocus;
      node != null;
      node = node.parent
    ) {
      if (node is _SelectableFocusNode) return node.id;
    }
    return null;
  }

  /// Whether the keyboard is on an item itself, and not on a control in it.
  static bool get focusIsOnItem {
    for (
      var node = FocusManager.instance.primaryFocus?.parent;
      node != null;
      node = node.parent
    ) {
      if (node is _SelectableFocusNode) return true;
      if (node.canRequestFocus && !node.skipTraversal) return false;
    }
    return false;
  }

  /// Gives the keyboard to the item called [id] below [root], if it is built.
  static bool focusWithin(FocusNode root, String id) {
    final scope = root.descendants
        .whereType<_SelectableFocusNode>()
        .firstWhereOrNull((node) => node.id.id == id);
    final item = scope?.descendants.firstWhereOrNull(
      (node) => node.canRequestFocus && !node.skipTraversal,
    );
    item?.requestFocus();
    return item != null;
  }

  /// Where the item [id] is on the screen, or null while it is not built.
  static Rect? placeOf(SelectableIdentifier id) =>
      _all.firstWhereOrNull((node) => node.id == id)?.rect;

  /// The built item of [among] that stands nearest to [place].
  static SelectableIdentifier? nearest(
    Offset place, {
    required Set<SelectableIdentifier> among,
  }) => _all
      .where((node) => among.contains(node.id))
      .map((node) => (id: node.id, away: _away(node.rect, place & Size.zero)))
      .fold<({SelectableIdentifier id, int away})?>(
        null,
        (best, next) => best == null || next.away < best.away ? next : best,
      )
      ?.id;

  /// Moves the keyboard to the item [id] and glides it into view, or returns
  /// false while it is not built.
  ///
  /// With [stays] the list does not move, for an item under the pointer.
  static bool focus(SelectableIdentifier id, {bool stays = false}) {
    final target = _all
        .where((node) => node.id == id)
        .map((node) => node.target)
        .nonNulls
        .firstOrNull;
    if (target == null) return false;
    stays ? target.requestFocus() : _goTo(target);
    return true;
  }

  /// Moves the keyboard to what stands nearest to [place], and of two equally
  /// near to the one after it. It passes over [except] and what is in [outside].
  static void focusNearest(
    Rect place, {
    Iterable<SelectableIdentifier> except = const [],
    FocusNode? outside,
  }) {
    final near =
        [
          for (final node in _all)
            if (!except.contains(node.id) &&
                (outside == null || !node.ancestors.contains(outside)))
              if (node.target case final target?)
                (
                  target: target,
                  away: _away(node.rect, place),
                  before:
                      node.rect.top < place.top ||
                      node.rect.top == place.top && node.rect.left < place.left,
                ),
        ].sortedByCompare(
          (it) => (it.away, it.before ? 1 : 0),
          (a, b) => a.$1 == b.$1 ? a.$2 - b.$2 : a.$1 - b.$1,
        );
    final target = near.firstOrNull?.target;
    if (target == null) return;
    _goTo(target);
  }

  static int _away(Rect one, Rect other) {
    final across = max(0, max(one.left - other.right, other.left - one.right));
    final along = max(0, max(one.top - other.bottom, other.top - one.bottom));
    return (across * across + along * along).round();
  }

  static Iterable<_SelectableFocusNode> get _all => FocusManager
      .instance
      .rootScope
      .descendants
      .whereType<_SelectableFocusNode>()
      .where((node) => node.context != null);

  static void _goTo(FocusNode target) {
    target.requestFocus();
    glideToMiddle(target.context!);
  }

  @override
  Widget build(BuildContext context) {
    final node = useMemoized(() => _SelectableFocusNode(id))..id = id;
    useEffect(() => node.dispose, [node]);
    return Focus(
      focusNode: node,
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      child: child,
    );
  }
}

final class _SelectableFocusNode extends FocusNode {
  _SelectableFocusNode(this.id)
    : super(canRequestFocus: false, skipTraversal: true);

  SelectableIdentifier id;

  /// What takes the keyboard in it, or null while nothing may, such as in a row
  /// that leaves.
  FocusNode? get target =>
      descendants.firstWhereOrNull((node) => node.canRequestFocus);
}

/// Combines selection gestures, focus handling, context actions, and item UI.
///
/// [selectableId] participates in provider selection. [focusNode] tracks
/// keyboard focus independently, and [builder] receives both states so callers
/// can render their distinction. Activation dispatches the shared selector
/// intent before updating the canonical selection.
class Selector extends HookConsumerWidget {
  const Selector({
    required this.selectableId,
    required this.builder,
    required this.focusNode,
    this.onDoubleTap,
    this.onActivate,
    super.key,
  });

  /// Identifier changed by taps and keyboard activation.
  final SelectableIdentifier selectableId;

  // ignore: avoid_positional_boolean_parameters
  final Widget Function(bool isSelected, bool isFocused, bool isHovered)
  builder;

  /// {@macro flutter.widgets.Focus.focusNode}
  final FocusNode focusNode;

  /// Optional callback for a double tap without changing selection semantics.
  final VoidCallback? onDoubleTap;

  /// What activating it from the keyboard does instead of selecting it.
  final VoidCallback? onActivate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isSelected = ref.watch(isSelectedProvider(selectableId));
    final isFocused = useState(false);
    final isHovered = useState(false);
    final controller = useMenuController();
    final anchorKey = useGlobalKey();
    final pendingContextPosition = useState<Offset?>(null);
    final contextThroughKeyboard = useRef(false);
    final contextTargets = useState<List<SelectableIdentifier>?>(null);

    // Many items stand on a page, so only the one whose menu was asked for
    // follows the selection and works out what can be done with it.
    final source = SelectionOperationsRoot.of(context);
    final captured = contextTargets.value;
    final selection = captured == null ? null : ref.watch(selectionProvider);
    final selected = captured == null ? null : ref.watch(selectedProvider);
    final operations = captured == null
        ? const <SelectionOperation>[]
        : source.operationsForTargets(ref, captured) ??
              source.operationsFor(ref, selected?.value ?? const []);

    useFocusedChange(focusNode, ({required hasFocus}) {
      isFocused.value = hasFocus;
      if (!hasFocus && pendingContextPosition.value != null) {
        pendingContextPosition.value = null;
        contextTargets.value = null;
      }
      return null;
    }, [focusNode]);

    void activateContext(
      Offset globalPosition, {
      bool throughKeyboard = false,
    }) {
      if (!ref.read(selectionProvider).contains(selectableId)) {
        ref.read(selectionProvider.notifier).selectAll([selectableId]);
      }
      contextTargets.value = List.of(ref.read(selectionProvider));
      focusNode.requestFocus();
      contextThroughKeyboard.value = throughKeyboard;
      pendingContextPosition.value = globalPosition;
    }

    void activate(void Function(Selection selection) change) {
      Actions.maybeInvoke(
        context,
        SelectedSelectorIntent(
          selectableId: selectableId,
          focusNode: focusNode,
          throughTap: false,
          throughActivateIntent: true,
        ),
      );
      change(ref.read(selectionProvider.notifier));
    }

    useEffect(() {
      final position = pendingContextPosition.value;
      if (position == null || selected == null) return null;
      var active = true;
      void opensNothing() =>
          pendingContextPosition.value = contextTargets.value = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!active || !context.mounted) return;
        if (!ref.read(selectionProvider).contains(selectableId) ||
            !focusNode.hasFocus) {
          return opensNothing();
        }
        if (selected.isLoading) return;
        if (selected.hasError || operations.isEmpty) return opensNothing();
        final anchor = anchorKey.currentContext?.findRenderObject();
        if (anchor is! RenderBox || !anchor.attached) return opensNothing();
        pendingContextPosition.value = null;
        final local = anchor.globalToLocal(position);
        if (contextThroughKeyboard.value) {
          ContextMenuRegion.openWithKeyboard(controller, position: local);
        } else {
          controller.open(position: local);
        }
      });
      return () => active = false;
    }, [pendingContextPosition.value, selection, selected, source]);

    final focusAnimation = useAnimationController(
      duration: 200.ms,
      initialValue: 0.0,
    );

    useEffect(() {
      if (!isFocused.value) return null;
      if (focusAnimation.isAnimating) return null;
      focusAnimation.forward(from: 0.0);
      return null;
    }, [isFocused.value]);

    // The item is one control for assistive technology: its selection,
    // focus and tap merge with the text it shows, so a screen reader names
    // and activates it by what a sighted user reads, however deep the item
    // nests that text. Activating it does what a tap does.
    return KeyedSubtree(
      key: Key(selectableId.id),
      child: MergeSemantics(
        child: Semantics(
          button: true,
          selected: isSelected,
          child: ContextMenuRegion(
            key: anchorKey,
            onClose: () => contextTargets.value = null,
            items: selectionOperationMenuItems(operations, ref),
            enableGestures: false,
            controller: controller,
            child: GestureDetector(
              onSecondaryTapUp: (details) =>
                  activateContext(details.globalPosition),
              onLongPressStart: (details) =>
                  activateContext(details.globalPosition),
              onDoubleTap: onDoubleTap,
              onTapUp: ContextMenuRegion.onTapUp(
                controller,
                onContextTap: (details) =>
                    activateContext(details.globalPosition),
                orElse: (_) {
                  Actions.maybeInvoke(
                    context,
                    SelectedSelectorIntent(
                      selectableId: selectableId,
                      focusNode: focusNode,
                      throughTap: true,
                      throughActivateIntent: false,
                    ),
                  );
                  ref
                      .read(selectionProvider.notifier)
                      .press(selectableId, order: SelectionOrder.of(context));
                  // A ring around what was just let go would look selected.
                  if (ref.read(selectionProvider).isEmpty) {
                    focusNode.unfocus();
                  } else {
                    focusNode.requestFocus();
                  }
                },
              ),
              child: SelectableScope(
                id: selectableId,
                child: RegisteredActionShortcuts(
                  shortcuts: [
                    ActionShortcut(
                      command: ItemCommands.openMenu,
                      priority: 0,
                      onInvoke: (_) {
                        final anchor = anchorKey.currentContext
                            ?.findRenderObject();
                        if (anchor is RenderBox && anchor.attached) {
                          activateContext(
                            anchor.localToGlobal(
                              anchor.size.center(Offset.zero),
                            ),
                            throughKeyboard: true,
                          );
                        }
                      },
                    ),
                    ActionShortcut(
                      command: ItemCommands.addToSelection,
                      priority: 0,
                      onInvoke: (_) => activate(
                        (selection) => selection.toggle(selectableId),
                      ),
                    ),
                    ActionShortcut.direction(
                      command: ItemCommands.extendSelection,
                      priority: 0,
                      show: false,
                      onDirection: (ref, direction) =>
                          _reachOn(context, ref, direction),
                    ),
                  ],
                  child: FocusableActionDetector(
                    focusNode: focusNode,
                    onShowHoverHighlight: (hover) => isHovered.value = hover,
                    mouseCursor: SystemMouseCursors.click,
                    actions: {
                      ActivateIntent: CallbackAction(
                        onInvoke: (_) => switch (onActivate) {
                          final instead? => instead(),
                          null => activate(
                            (selection) =>
                                selection.selectOrRelease(selectableId),
                          ),
                        },
                      ),
                    },
                    child: PixelScaleTransition(
                      pixelScale: TweenSequence<double>([
                        TweenSequenceItem<double>(
                          tween: Tween<double>(
                            begin: 0,
                            end: 15,
                          ).curved(Curves.easeInOutCubicEmphasized),
                          weight: .5,
                        ),
                        TweenSequenceItem<double>(
                          tween: Tween<double>(
                            begin: 15,
                            end: 0,
                          ).curved(Curves.easeInOut),
                          weight: .5,
                        ),
                      ]).animate(focusAnimation),
                      child: HookBuilder(
                        builder: (context) {
                          return builder(
                            isSelected,
                            isFocused.value,
                            isHovered.value,
                          );
                        },
                      ),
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
}

/// Moves the keyboard in a direction and lets the range end where it comes.
///
/// The keyboard stays in the list, so the last item is where a range stops.
void _reachOn(BuildContext context, WidgetRef ref, TraversalDirection way) {
  final from = SelectableScope.primaryFocusedId();
  final before = FocusManager.instance.primaryFocus;
  if (from == null || before == null) return;
  final selection = ref.read(selectionProvider.notifier);
  final order = SelectionOrder.of(context);
  if (ref.read(selectionProvider).isEmpty) selection.select(from);

  bool followed() {
    FocusManager.instance.applyFocusChangesIfNeeded();
    if (FocusManager.instance.primaryFocus == before) return false;
    final to = SelectableScope.primaryFocusedId();
    if (to == null || order.isNotEmpty && !order.contains(to)) {
      before.requestFocus();
    } else if (to != from) {
      selection.reach(to, order: order);
    }
    return true;
  }

  Actions.maybeInvoke(context, DirectionalFocusIntent(way));
  if (followed()) return;
  // A graph first builds what is far away, and goes there after the frame.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (context.mounted) followed();
  });
}

/// Describes how a selector activation entered the shared action pipeline.
class SelectedSelectorIntent extends Intent {
  const SelectedSelectorIntent({
    required this.selectableId,
    required this.focusNode,
    required this.throughTap,
    required this.throughActivateIntent,
  });

  final SelectableIdentifier selectableId;
  final FocusNode focusNode;

  /// Whether the activation originated from a pointer tap.
  final bool throughTap;

  /// Whether the activation originated from Flutter's activate intent.
  final bool throughActivateIntent;
}
