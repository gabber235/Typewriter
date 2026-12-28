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

  /// Gives the keyboard to the item called [id] below [root], if it is built.
  static bool focus(String id, {required FocusNode root}) {
    final scope = root.descendants
        .whereType<_SelectableFocusNode>()
        .firstWhereOrNull((node) => node.id.id == id);
    final item = scope?.descendants.firstWhereOrNull(
      (node) => node.canRequestFocus && !node.skipTraversal,
    );
    item?.requestFocus();
    return item != null;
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
    final selection = ref.watch(selectionProvider);
    final selected = ref.watch(selectedProvider);

    final source = SelectionOperationsRoot.of(context);
    final captured = contextTargets.value;
    final operations =
        (captured == null
            ? null
            : source.operationsForTargets(ref, captured)) ??
        source.operationsFor(ref, selected.value ?? const []);

    useFocusedChange(focusNode, ({required hasFocus}) {
      isFocused.value = hasFocus;
      if (!hasFocus) pendingContextPosition.value = null;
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

    void activate({bool? isMultiSelect}) {
      Actions.maybeInvoke(
        context,
        SelectedSelectorIntent(
          selectableId: selectableId,
          focusNode: focusNode,
          throughTap: false,
          throughActivateIntent: true,
        ),
      );
      ref
          .read(selectionProvider.notifier)
          .select(selectableId, isMultiSelect: isMultiSelect);
    }

    useEffect(() {
      final position = pendingContextPosition.value;
      if (position == null) return null;
      var active = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!active || !context.mounted) return;
        if (!ref.read(selectionProvider).contains(selectableId) ||
            !focusNode.hasFocus) {
          pendingContextPosition.value = null;
          return;
        }
        if (selected.isLoading) return;
        pendingContextPosition.value = null;
        if (selected.hasError || operations.isEmpty) return;
        final anchor = anchorKey.currentContext?.findRenderObject();
        if (anchor is! RenderBox || !anchor.attached) return;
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
    // nests that text. Activating it selects, as a tap does.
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
                  ref.read(selectionProvider.notifier).select(selectableId);
                  focusNode.requestFocus();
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
                      onInvoke: (_) => activate(isMultiSelect: true),
                    ),
                  ],
                  child: FocusableActionDetector(
                    focusNode: focusNode,
                    onShowHoverHighlight: (hover) => isHovered.value = hover,
                    mouseCursor: SystemMouseCursors.click,
                    actions: {
                      ActivateIntent: CallbackAction(
                        onInvoke: (_) => activate(),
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
