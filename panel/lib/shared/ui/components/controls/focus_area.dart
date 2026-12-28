import "package:typewriter_panel/typewriter_panel.dart";

/// A part of the screen that holds other controls, which the keyboard moves
/// over as one and can go into.
///
/// It works like a [FocusBlock], but what is inside has the keyboard itself.
/// Enter goes to the control a person used last, or else the first. The
/// direction keys move inside, and once nothing is left that way they go on to
/// what comes after the area. Tab stays inside, and Escape comes back out.
///
/// Areas go inside each other as deep as needed. Enter goes one deeper and
/// Escape one back, and the ring of the area a person is in glows while the
/// ones around it stay faint.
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

  /// Moves to what is next in [direction]. With nothing left there, it goes on
  /// from the area around it, and from the one around that.
  static void _move(TraversalDirection direction) {
    final from = primaryFocus;
    if (from == null || from.focusInDirection(direction)) return;
    for (final area in from.ancestors.whereType<_AreaNode>()) {
      // Seen from outside it is one thing, and what is in it is not next to it.
      area
        ..descendantsAreTraversable = false
        ..requestFocus();
      if (area.focusInDirection(direction)) return;
      area.descendantsAreTraversable = true;
    }
    from.requestFocus();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final node = useMemoized(_AreaNode.new);
    useEffect(() => node.dispose, [node]);
    final inner = useFocusScopeNode(debugLabel: "Inside a focus area");
    final standing = useState(false);
    final inside = useState(false);
    final deeper = useState(false);
    useEffect(() {
      void moved() {
        if (!context.mounted) return;
        standing.value = node.hasPrimaryFocus;
        inside.value = inner.hasFocus;
        final now = FocusManager.instance.primaryFocus;
        deeper.value =
            inner.hasFocus && now != inner && now?.nearestScope != inner;
      }

      FocusManager.instance.addListener(moved);
      return () => FocusManager.instance.removeListener(moved);
    }, [node, inner]);

    void enter() {
      node.descendantsAreTraversable = true;
      final last = inner.focusedChild;
      final first = last != null && last.canRequestFocus
          ? last
          : ReadingOrderTraversalPolicy().findFirstFocus(
              inner,
              ignoreCurrentFocus: true,
            );
      // Nothing inside takes the keyboard, so there is nowhere to go.
      if (first == null || first == inner) {
        node.descendantsAreTraversable = false;
        return;
      }
      first.requestFocus();
    }

    return Actions(
      actions: {
        if (standing.value)
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              enter();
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
        if (inside.value)
          DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
            onInvoke: (intent) {
              _move(intent.direction);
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
          // From outside it is one thing.
          descendantsAreTraversable: inside.value,
          child: BlockRing(
            focus: inside.value
                ? BlockFocus.inside
                : standing.value
                ? BlockFocus.standing
                : BlockFocus.away,
            faint: deeper.value,
            radius: radius,
            child: FocusScope.withExternalFocusNode(
              focusScopeNode: inner,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The place of a whole [FocusArea] among what is around it.
class _AreaNode extends FocusNode {
  _AreaNode() : super(debugLabel: "Focus area");
}
