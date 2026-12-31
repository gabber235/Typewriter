import "package:typewriter_panel/typewriter_panel.dart";

/// Answers [shortcuts] wherever the keyboard is on the page, before what has it
/// does, for something that stays open until a person closes it.
///
/// It leaves the keys alone while a person types or is in another mode, and
/// while a menu, a dialog or another page lies over this one. A key that also
/// presses what has the keyboard, such as Space on a button, does that. Only an
/// item of the page, such as a card, gives it up.
class AnswersAnywhere extends HookConsumerWidget {
  const AnswersAnywhere({
    required this.shortcuts,
    required this.child,
    super.key,
  });

  final List<ActionShortcut> shortcuts;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final latest = useRef(shortcuts)..value = shortcuts;
    useEffect(() {
      KeyEventResult answer(KeyEvent event) {
        if (event is KeyUpEvent || !context.mounted || _covered(context)) {
          return KeyEventResult.ignored;
        }
        if (ref.read(activeCommandModeProvider) != CommandMode.normal) {
          return KeyEventResult.ignored;
        }
        final bindings = ref.read(keyBindingsProvider);
        if (bindings.read(ItemCommands.activate, event) != null && _pressable) {
          return KeyEventResult.ignored;
        }
        for (final action in latest.value) {
          final bound = bindings.read(action.command, event);
          final invoke = bound == null ? null : action.invokeFor(bound);
          if (invoke == null) continue;
          if (event is KeyDownEvent || action.command.repeats) {
            if (invoke(ref) case final Future<void> running) {
              unawaited(running);
            }
          }
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      }

      FocusManager.instance.addEarlyKeyEventHandler(answer);
      return () => FocusManager.instance.removeEarlyKeyEventHandler(answer);
    }, const []);
    return ActionSet(shortcuts: shortcuts, child: child);
  }

  /// Whether the keyboard is on something that it can press.
  static bool get _pressable {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null || SelectableScope.focusIsOnItem) return false;
    return Actions.maybeFind<ActivateIntent>(focused) != null;
  }

  static bool _covered(BuildContext context) {
    final focused = FocusManager.instance.primaryFocus?.context;
    return PopupFocusHold.routesHolding(context)
            .any((route) => !route.isCurrent) ||
        focused?.findAncestorWidgetOfExactType<PopupFocusHold>() != null;
  }
}
