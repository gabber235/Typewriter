import "package:typewriter_panel/typewriter_panel.dart";

/// Deletes the selected [links] of one Realm, as one edit that one undo takes
/// back.
final class DeleteLinksOperation extends ShortcutableOperation {
  const DeleteLinksOperation(this.links);

  final List<AuthoringLinkIdentifier> links;

  @override
  String get name => "Delete";
  @override
  String get description => links.length == 1
      ? "Take this link out of the chain"
      : "Take these links out of their chains";
  @override
  Command get command => ItemCommands.delete;
  @override
  Object get menuGroup => ResourceOperationMenuGroup.destructive;
  @override
  ButtonHold get hold => const ButtonHold.light("You can undo this.");
  @override
  bool canExecuteOn(List<Selectable> selection) => true;

  @override
  void executeOn(WidgetRef ref) {
    final result = ref
        .read(realmEditingProvider(links.first.scope))
        .edit(
          label: links.length == 1 ? "Delete link" : "Delete links",
          apply: (edit) {
            for (final link in links) {
              edit.deleteLink(link.location);
            }
          },
        );
    if (result case EditStageRejected()) {
      result.report(ref.context);
      return;
    }
    ref.read(selectionProvider.notifier).unselectAll(links);
  }

  @override
  MenuItem menuItem(WidgetRef ref) => MenuItem(
    label: name,
    icon: const Icon(Icons.delete_outline_rounded),
    color: ref.context.colors.contentDanger,
    command: command,
    hold: hold,
    onPressed: () => executeOn(ref),
  );

  @override
  Widget inspectorButton(List<Selectable> selection) => Consumer(
    builder: (context, ref, _) => Button(
      label: links.length == 1 ? name : "$name (${links.length})",
      icon: const Icon(Icons.delete_outline_rounded),
      strength: ButtonStrength.plain,
      size: ButtonSize.small,
      color: context.colors.contentDanger,
      hold: hold,
      onPressed: () => executeOn(ref),
    ),
  );
}
