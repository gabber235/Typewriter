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
    this.onTyped,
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

  /// Goes to what a person types, such as "15" or "au", and tells whether
  /// anything is called so. Receives an empty text once they are done typing.
  ///
  /// The letters that move what is inside only count as typed after another one,
  /// or when the next one makes a name with them.
  final bool Function(String typed)? onTyped;

  /// What else works inside.
  final List<ActionShortcut> shortcuts;
  final bool enabled;

  /// Whether the keyboard stands on it when it appears.
  final bool autofocus;

  /// Whether the keyboard is inside as soon as it appears, for a block a person
  /// opened to use it.
  final bool entersAtOnce;
  final double radius;

  /// How long a person may think before the next letter starts a new name.
  static const _typingPause = Duration(milliseconds: 1400);

  /// A letter that moved something still begins a name this soon after.
  static const _moveCounts = Duration(milliseconds: 700);

  static final _character = RegExp(r"^[\p{L}\p{N}]$", unicode: true);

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

    final typed = useRef("");
    final typedEnd = useRef<Timer?>(null);
    final moved = useRef<_LetterMove?>(null);
    useEffect(
      () =>
          () => typedEnd.value?.cancel(),
      const [],
    );

    void stopTyping() {
      typedEnd.value?.cancel();
      moved.value = null;
      if (typed.value.isEmpty) return;
      typed.value = "";
      onTyped?.call("");
    }

    void leave() {
      stopTyping();
      entered.value = false;
      onLeave?.call();
    }

    final inside = reached.value && entered.value;
    bool type(String next) {
      if (!(onTyped?.call(next) ?? false)) return false;
      typed.value = next;
      moved.value = null;
      typedEnd.value?.cancel();
      typedEnd.value = Timer(_typingPause, () {
        if (context.mounted) stopTyping();
      });
      if (!entered.value) enter();
      return true;
    }

    /// Reads [event] as part of a name. False when it is something else.
    bool readTyped(KeyEvent event) {
      final now = typed.value;
      if (now.isNotEmpty) {
        if (NavigationCommands.dismiss.read(event) != null) {
          stopTyping();
          return true;
        }
        if (FieldCommands.eraseBefore.read(event) != null) {
          final left = now.characters.skipLast(1).string;
          left.isEmpty ? stopTyping() : type(left);
          return true;
        }
      }
      final letter = event.character?.toLowerCase() ?? "";
      if (HeldKey.primary.isHeld || !_character.hasMatch(letter)) return false;
      final way = FieldCommands.changeValue.readIn(context, event)?.argument;
      final before = moved.value;
      moved.value = null;
      if (now.isNotEmpty) {
        if (type("$now$letter")) return true;
      } else if (before != null &&
          clock.now().difference(before.at) < _moveCounts) {
        // It was the start of a name after all, so its move is taken back.
        onMove(before.back);
        if (type("${before.letter}$letter")) return true;
        onMove(before.way);
      }
      if (way is TraversalDirection) {
        stopTyping();
        if (inside) moved.value = _LetterMove(letter, way, clock.now());
        return false;
      }
      // Nothing is called that, so this letter may begin another name.
      return type(letter) || now.isNotEmpty;
    }

    final focus = !reached.value
        ? BlockFocus.away
        : entered.value
        ? BlockFocus.inside
        : BlockFocus.standing;
    return Actions(
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            if (!inside) {
              enter();
            } else if (onActivate case final activate?) {
              stopTyping();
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
              onDirection: (_, direction) {
                final letter = moved.value;
                stopTyping();
                moved.value = letter;
                onMove(direction);
              },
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
            if (has) return;
            entered.value = false;
            stopTyping();
          },
          onKeyEvent: onTyped == null
              ? null
              : (_, event) => event is KeyDownEvent && readTyped(event)
                    ? KeyEventResult.handled
                    : KeyEventResult.ignored,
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

/// A letter that moved something, and may yet turn out to begin a name.
@immutable
final class _LetterMove {
  const _LetterMove(this.letter, this.way, this.at);

  final String letter;
  final TraversalDirection way;
  final DateTime at;

  TraversalDirection get back => switch (way) {
    TraversalDirection.up => TraversalDirection.down,
    TraversalDirection.down => TraversalDirection.up,
    TraversalDirection.left => TraversalDirection.right,
    TraversalDirection.right => TraversalDirection.left,
  };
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
