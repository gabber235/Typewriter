import "package:typewriter_panel/typewriter_panel.dart";

part "unbind_operation.g.dart";

/// Presses the unlink button of the inspector, for the keys that do the same.
@Riverpod(keepAlive: true)
Raw<ButtonController> unlinkButton(Ref ref) {
  final controller = ButtonController();
  ref.onDispose(controller.dispose);
  return controller;
}

/// Advertises unbinding for one selectable.
///
/// The callback owns the resource side effect. [UnbindOperation] invokes
/// callbacks serially and keeps failed items selected for retry.
class UnbindSelectionCapability extends SelectionCapability {
  UnbindSelectionCapability({required this.onUnbind});
  final FutureOr<void> Function() onUnbind;
}

/// Unbinds the selected items when every item supports unbinding.
///
/// Successful items are removed from canonical selection. Failed items remain
/// selected and are reported together after the batch completes.
class UnbindOperation extends ShortcutableOperation {
  const UnbindOperation();

  @override
  String get name => "Unlink";

  @override
  String get description => "Unlink selected items";

  @override
  Command get command => ItemCommands.unlink;

  @override
  ActionShortcut shortcutFor(List<Selectable> selection) => ActionShortcut(
    command: command,
    label: name,
    description: description,
    priority: 10,
    hold: _hold(selection),
    destructive: true,
    onInvoke: (ref) => ref.read(unlinkButtonProvider).press(),
    onHeld: (ref) => ref.read(unlinkButtonProvider).act(),
  );

  static ButtonHold _hold(List<Selectable> selection) => ButtonHold.heavy(
    "${describeSelection(selection)} "
    "${selection.length == 1 ? "is" : "are"} disconnected.",
  );

  @override
  bool canExecuteOn(List<Selectable> selection) =>
      selection.allHaveCapability<UnbindSelectionCapability>();

  @override
  FutureOr<void> executeOn(WidgetRef ref) async {
    final selection = ref.read(selectedProvider).requireValue;

    final callbacks = <(Selectable, Future<void> Function())>[];
    for (final (s, op)
        in selection
            .collectCapabilitiesWithSelectables<UnbindSelectionCapability>()) {
      callbacks.add((s, () async => await op.onUnbind()));
    }

    final errors = <(Selectable, Object)>[];
    for (final (selectable, callback) in callbacks) {
      try {
        await callback();
      } on Object catch (e) {
        errors.add((selectable, e));
      }
    }

    if (!ref.context.mounted) return;
    final removed = selection
        .map((s) => s.id)
        .where((id) => errors.none((e) => e.$1.id == id))
        .toList();
    ref.read(selectionProvider.notifier).unselectAll(removed);
    if (errors.isEmpty) return;
    await showOperationErrorsPopup(ref.context, errors, selection, "Unlink");
  }

  @override
  MenuItem menuItem(WidgetRef ref) {
    return MenuItem(
      icon: const Icon(Icons.link_off),
      label: "Unlink",
      color: ref.context.colors.contentWarning,
      hold: _hold(ref.read(selectedProvider).requireValue),
      onPressed: () => executeOn(ref),
    );
  }

  @override
  Widget inspectorButton(List<Selectable> selection) =>
      UnbindOperationButton(selection: selection, operation: this);
}

/// Inspector control for [UnbindOperation], including the count.
class UnbindOperationButton extends HookConsumerWidget {
  const UnbindOperationButton({
    required this.selection,
    required this.operation,
    super.key,
  });

  final List<Selectable> selection;
  final UnbindOperation operation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Button(
      label: selection.length > 1 ? "Unlink (${selection.length})" : "Unlink",
      icon: const Icon(Icons.link_off),
      strength: ButtonStrength.solid,
      color: context.colors.warning,
      command: operation.command,
      hold: UnbindOperation._hold(selection),
      controller: ref.watch(unlinkButtonProvider),
      onPressed: () async {
        await operation.executeOn(ref);
      },
    );
  }
}
