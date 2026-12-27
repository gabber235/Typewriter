import "package:typewriter_panel/typewriter_panel.dart";

/// Where the keyboard is with a [FocusBlock].
enum BlockFocus {
  away,

  /// It passes by: the direction keys go on to the next control.
  standing,

  /// It works in the block: the direction keys belong to the block.
  inside,
}

/// A part of the screen the keyboard moves over as one, and can go into.
///
/// Going through the panel only *stands* on it: a thin ring shows where you
/// are, and the direction keys go on to the next control. Enter goes in, the
/// ring glows, and the arrows and the letters both move what is inside. Escape
/// goes back out, just like a text field. A click goes in at once.
///
/// The block itself has the keyboard and moves something of its own, such as a
/// pin on a map. A part that holds other controls is a [FocusArea].
class FocusBlock extends HookConsumerWidget {
  const FocusBlock({
    required this.builder,
    required this.onMove,
    this.onMoveFinely,
    this.onActivate,
    this.onLeave,
    this.shortcuts = const [],
    this.enabled = true,
    this.autofocus = false,
    this.entersAtOnce = false,
    this.radius = 10,
    super.key,
  });

  /// Draws the block. Its last argument goes into it, for a pointer.
  final Widget Function(
    BuildContext context,
    BlockFocus focus,
    VoidCallback enter,
  )
  builder;

  /// Moves what is inside one step, or a bigger one while
  /// [HeldCommands.biggerSteps] is held.
  final ValueChanged<TraversalDirection> onMove;

  /// Moves what is inside by the smallest step, or null when it has no steps
  /// that small.
  final ValueChanged<TraversalDirection>? onMoveFinely;

  /// What Enter does inside. Without it Enter goes back out.
  final VoidCallback? onActivate;

  /// Told when a person goes back out with the keyboard.
  final VoidCallback? onLeave;

  /// What else works inside.
  final List<ActionShortcut> shortcuts;
  final bool enabled;

  /// Whether the keyboard stands on it when it appears.
  final bool autofocus;

  /// Whether the keyboard is inside as soon as it appears, for a block a person
  /// opened to use it.
  final bool entersAtOnce;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final node = useFocusNode(debugLabel: "Focus block");
    final reached = useState(false);
    final entered = useState(entersAtOnce);
    useEffect(() {
      if (entersAtOnce) node.requestFocus();
      return null;
    }, const []);

    void enter() {
      if (!enabled) return;
      entered.value = true;
      node.requestFocus();
    }

    void leave() {
      entered.value = false;
      onLeave?.call();
    }

    final focus = !reached.value
        ? BlockFocus.away
        : entered.value
        ? BlockFocus.inside
        : BlockFocus.standing;
    final inside = focus == BlockFocus.inside;
    return Actions(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            if (!inside) {
              enter();
            } else if (onActivate case final activate?) {
              activate();
            } else {
              leave();
            }
            return null;
          },
        ),
        if (inside)
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              leave();
              return null;
            },
          ),
      },
      child: ManagedActionSet(
        shortcuts: [
          if (!inside)
            const ActionShortcut(
              command: ItemCommands.activate,
              label: "Go inside",
              priority: 100,
            )
          else ...[
            ActionShortcut.direction(
              command: FieldCommands.changeValue,
              priority: 100,
              onDirection: (_, direction) => onMove(direction),
            ),
            if (onMoveFinely case final onMoveFinely?)
              ActionShortcut.direction(
                command: FieldCommands.changeFinely,
                priority: 99,
                onDirection: (_, direction) => onMoveFinely(direction),
              ),
            ...shortcuts,
          ],
        ],
        child: Focus(
          focusNode: node,
          canRequestFocus: enabled,
          autofocus: autofocus,
          onFocusChange: (has) {
            reached.value = has;
            if (!has) entered.value = false;
          },
          child: BlockRing(
            focus: focus,
            radius: radius,
            child: builder(context, focus, enter),
          ),
        ),
      ),
    );
  }
}

/// The ring around a part of the screen the keyboard can go into: thin while a
/// person stands on it, and glowing while they are inside.
class BlockRing extends HookWidget {
  const BlockRing({
    required this.focus,
    required this.radius,
    required this.child,
    this.faint = false,
    super.key,
  });

  final BlockFocus focus;
  final double radius;

  /// Whether a person is inside something else in it, which matters more.
  final bool faint;
  final Widget child;

  static const _gap = 3.0;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    // A small window is used by touch, where nothing shows a keyboard.
    final ring = useSpringTo(
      focus == BlockFocus.away || context.isMobile
          ? 0
          : faint
          ? 0.35
          : 1,
      still: still,
      stiffness: 1600,
      damping: 80,
    );
    final working = useSpringTo(
      focus == BlockFocus.inside && !faint ? 1 : 0,
      still: still,
      stiffness: 1600,
      damping: 80,
    );
    return ListenableBuilder(
      listenable: Listenable.merge([ring.controller, working.controller]),
      builder: (context, child) => CustomPaint(
        foregroundPainter: RingPainter(
          color: context.colors.focusRing.withValues(
            alpha: clampDouble(ring.value, 0, 1),
          ),
          borderRadius: BorderRadius.circular(radius + _gap),
          working: clampDouble(working.value, 0, 1),
          gap: _gap,
        ),
        child: child,
      ),
      child: child,
    );
  }
}
