import "package:typewriter_panel/typewriter_panel.dart";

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
  bool canExecuteOn(List<Selectable> selection) =>
      selection.allHaveCapability<UnbindSelectionCapability>();

  @override
  FutureOr<void> executeOn(WidgetRef ref) async {
    final selection = ref.read(selectedProvider).requireValue;

    final context = ref.context;
    final colors = context.colors;

    final confirmed = await showConfirmationDialogue(
      context: context,
      title: "Unlink ${describeSelection(selection)}?",
      content: selection.length == 1
          ? "This disconnects it."
          : "This disconnects them.",
      confirmText: "Unlink",
      confirmIcon: Fa6Solid.link_slash,
      confirmColor: colors.warning,
      onConfirmColor: colors.onWarning,
    );
    if (!confirmed) return;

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
      onPressed: () => executeOn(ref),
    );
  }

  @override
  Widget inspectorButton(List<Selectable> selection) =>
      UnbindOperationButton(selection: selection, operation: this);
}

/// Inspector control for [UnbindOperation], including confirmation and count.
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
    final colors = context.colors;
    return OperationButton.filledIcon(
      operation: operation,
      onPressed: () async {
        await operation.executeOn(ref);
      },
      style: FilledButton.styleFrom(
        foregroundColor: colors.onWarning,
        backgroundColor: colors.warning,
      ),
      icon: const Icon(Icons.link_off, size: 16),
      label: Text(
        selection.length > 1 ? "Unlink (${selection.length})" : "Unlink",
      ),
    );
  }
}
