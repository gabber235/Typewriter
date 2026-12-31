import "package:typewriter_panel/typewriter_panel.dart";

/// Lets [ItemCommands.mainAction] press the main button of a dialog from
/// anywhere in it, also while typing.
///
/// The main button is the [Button] with [ButtonStrength.solid], which offers
/// itself and shows the keys. Of more than one, the last to appear counts.
/// [showAdvancedDialog] puts this around every dialog.
class DialogMainAction extends HookConsumerWidget {
  const DialogMainAction({required this.child, super.key});

  final Widget child;

  /// The main button of the dialog around [context], or null outside a dialog.
  static DialogMainButton? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DialogMain>()?.button;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final button = useMemoized(DialogMainButton.new);
    final more = ref.watch(dialogShortcutsProvider);
    final shortcuts = useMemoized(
      () => [
        ...more,
        ActionShortcut(
          command: ItemCommands.mainAction,
          priority: 10,
          show: false,
          onInvoke: (_) => button._press(),
        ),
      ],
      [more, button],
    );
    return ManagedActionSet(
      shortcuts: shortcuts,
      // Keeps the focus in here when nothing in the dialog takes it, or the
      // keys would reach nobody.
      child: FocusScope(
        autofocus: true,
        child: _DialogMain(button: button, child: child),
      ),
    );
  }
}

/// Keeps the buttons in [child] from being the main button of the dialog, for
/// content that brings buttons of its own.
class NotDialogMainAction extends StatelessWidget {
  const NotDialogMainAction({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => _DialogMain(button: null, child: child);
}

/// Knows how to press the main button of one dialog.
final class DialogMainButton {
  final _offers = <Object, VoidCallback?>{};

  /// Makes [press] what the keys do, or nothing while [press] is null. The
  /// [owner] offers again whenever this changes.
  void offer(Object owner, VoidCallback? press) => _offers[owner] = press;

  void withdraw(Object owner) => _offers.remove(owner);

  void _press() => _offers.values.lastOrNull?.call();
}

class _DialogMain extends InheritedWidget {
  const _DialogMain({required this.button, required super.child});

  final DialogMainButton? button;

  @override
  bool updateShouldNotify(_DialogMain oldWidget) => oldWidget.button != button;
}
