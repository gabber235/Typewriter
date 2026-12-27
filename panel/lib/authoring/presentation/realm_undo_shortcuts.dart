import "package:typewriter_panel/typewriter_panel.dart";

/// Takes [step] in the Realm of [scope] and tells the user when it could not.
/// Null while the user is in the middle of another interaction.
VoidCallback? _action(
  BuildContext context,
  WidgetRef ref,
  AuthoringScope scope,
  HistoryStep step,
) {
  final undo = ref.watch(realmUndoProvider(scope));
  if (ref.watch(currentInteractionModeProvider) is! NormalMode) return null;
  Future<void> take() async {
    final refusal = await undo.take(step).catchApiExceptionsAndDisplay(context);
    if (refusal != null && context.mounted) {
      showErrorSnackBar(context, refusal);
    }
  }

  return () => unawaited(take());
}

/// The same undo and redo as a menu, for a phone, which has no keys and shows
/// no action row.
class RealmHistoryButton extends ConsumerWidget {
  const RealmHistoryButton({required this.scope, super.key});

  final AuthoringScope scope;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MenuAnchor(
    menuChildren: [
      for (final (step, icon) in const [
        (HistoryStep.undo, Icons.undo),
        (HistoryStep.redo, Icons.redo),
      ])
        MenuItemButton(
          leadingIcon: Icon(icon, size: 18),
          onPressed: _action(context, ref, scope, step),
          child: Text(step.label),
        ),
    ],
    builder: (context, menu, _) => IconButton(
      tooltip: "Undo or redo",
      icon: const Icon(Icons.history, size: 18),
      onPressed: () => menu.isOpen ? menu.close() : menu.open(),
    ),
  );
}

/// Offers undo and redo of what the user saved in the active Realm, wherever
/// the keyboard focus is outside a text field. The action row shows a button
/// for each.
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
      child: ActionSet(shortcuts: actions, child: child),
    );
  }
}
