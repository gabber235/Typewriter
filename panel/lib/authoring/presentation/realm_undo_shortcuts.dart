import "package:typewriter_panel/typewriter_panel.dart";

/// Takes [step] in the Realm of [scope] and tells the user when it could not.
VoidCallback _take(
  BuildContext context,
  WidgetRef ref,
  AuthoringScope scope,
  HistoryStep step,
) {
  final undo = ref.watch(realmUndoProvider(scope));
  Future<void> take() async {
    final refusal = await undo.take(step).catchApiExceptionsAndDisplay(context);
    if (refusal != null && context.mounted) {
      Notices.of(context).problem(refusal);
    }
  }

  return () => unawaited(take());
}

/// [_take], or null while the user is in the middle of another interaction.
VoidCallback? _action(
  BuildContext context,
  WidgetRef ref,
  AuthoringScope scope,
  HistoryStep step,
) => ref.watch(currentInteractionModeProvider) is NormalMode
    ? _take(context, ref, scope, step)
    : null;

/// The same undo and redo as a menu, for a phone, which has no keys and shows
/// no action row.
class RealmHistoryButton extends HookConsumerWidget {
  const RealmHistoryButton({required this.scope, super.key});

  final AuthoringScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useMenuController();
    return ContextMenuRegion(
      enableGestures: false,
      controller: controller,
      items: [
        for (final (step, icon, command) in const [
          (HistoryStep.undo, Icons.undo_rounded, GeneralCommands.undo),
          (HistoryStep.redo, Icons.redo_rounded, GeneralCommands.redo),
        ])
          MenuItem(
            label: step.label,
            icon: Icon(icon),
            command: command,
            onPressed: _action(context, ref, scope, step),
          ),
      ],
      builder: (context, controller, _) => Button.icon(
        label: "Undo or redo",
        icon: const Icon(Icons.history_rounded),
        selected: controller.isOpen,
        onPressed: ContextMenuRegion.onPress(controller),
      ),
    );
  }
}

/// Offers undo and redo of what the user saved in the active Realm, wherever
/// the keyboard focus is outside a text field, or in one that holds nothing of
/// its own to undo. The action row shows a button for each.
class RealmUndoShortcuts extends ConsumerWidget {
  const RealmUndoShortcuts({
    required this.scope,
    required this.enabled,
    required this.child,
    super.key,
  });

  final AuthoringScope? scope;
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = this.scope;
    final undoLast = scope != null && enabled
        ? _take(context, ref, scope, HistoryStep.undo)
        : null;
    final actions = <ActionShortcut>[
      if (scope != null && enabled)
        for (final (step, command) in const [
          (HistoryStep.undo, GeneralCommands.undo),
          (HistoryStep.redo, GeneralCommands.redo),
        ])
          if (_action(context, ref, scope, step) case final act?)
            ActionShortcut(
              command: command,
              priority: 8,
              onInvoke: (_) => act(),
            ),
    ];
    return RegisteredActionShortcuts(
      shortcuts: actions,
      child: Actions(
        actions: {
          if (undoLast != null)
            UndoLastChangeIntent: CallbackAction<UndoLastChangeIntent>(
              onInvoke: (_) => undoLast(),
            ),
        },
        child: ActionSet(shortcuts: actions, child: child),
      ),
    );
  }
}
