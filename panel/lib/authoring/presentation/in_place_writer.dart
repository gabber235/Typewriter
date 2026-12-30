import "package:typewriter_panel/typewriter_panel.dart";

/// Keeps the keyboard in the first text of [child] while somebody writes there.
/// Writing ends when the keyboard goes anywhere else, and comes back to [item]
/// when it was only put down.
class InPlaceWriter extends HookWidget {
  const InPlaceWriter({
    required this.writing,
    required this.item,
    required this.onFinished,
    required this.child,
    super.key,
  });

  final bool writing;

  /// The focus of the whole item.
  final FocusNode item;
  final VoidCallback onFinished;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inside = useFocusNode(
      debugLabel: "InPlaceWriter",
      skipTraversal: true,
      canRequestFocus: false,
    );
    final finished = useRef(onFinished)..value = onFinished;
    useEffect(() {
      if (!writing) return null;
      var started = false;
      var over = false;
      void follow() {
        if (over || !started) return;
        final focus = FocusManager.instance.primaryFocus;
        if (focus != null && inside.descendants.contains(focus)) {
          if (_isText(focus)) return;
          item.requestFocus();
        }
        over = true;
        finished.value();
      }

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (over || !context.mounted) return;
        final text = inside.descendants.firstWhereOrNull(_isText);
        if (text == null) {
          over = true;
          return finished.value();
        }
        text.requestFocus();
        FocusManager.instance.applyFocusChangesIfNeeded();
        started = true;
      });
      FocusManager.instance.addListener(follow);
      return () {
        over = true;
        FocusManager.instance.removeListener(follow);
      };
    }, [writing]);
    return Focus(focusNode: inside, child: child);
  }

  static bool _isText(FocusNode node) =>
      node.context?.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// Tells when a person presses twice in a row on [child], without holding back
/// what the first press does.
class PressedTwice extends HookWidget {
  const PressedTwice({
    required this.onPressedTwice,
    required this.child,
    super.key,
  });

  final VoidCallback? onPressedTwice;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final first = useRef<PointerDownEvent?>(null);
    return Listener(
      onPointerDown: (down) {
        final told = onPressedTwice;
        if (told == null || down.buttons != kPrimaryButton) return;
        final before = first.value;
        final twice =
            before != null &&
            down.timeStamp - before.timeStamp < kDoubleTapTimeout &&
            (down.position - before.position).distance < kDoubleTapSlop;
        first.value = twice ? null : down;
        // The press itself comes after this, and lets go of what was selected.
        if (twice) {
          WidgetsBinding.instance.addPostFrameCallback((_) => told());
          WidgetsBinding.instance.scheduleFrame();
        }
      },
      child: child,
    );
  }
}
