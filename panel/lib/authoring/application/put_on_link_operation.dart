import "package:typewriter_panel/typewriter_panel.dart";

/// Puts an entry a person picks on the chain link [link], as dropping it there
/// does.
final class PutOnLinkOperation extends SelectionOperation {
  const PutOnLinkOperation(this.link);

  final AuthoringLinkIdentifier link;

  @override
  String get name => "Put an entry on this link";
  @override
  String get description => "Pick an entry to go between the two ends";
  @override
  bool canExecuteOn(List<Selectable> selection) => true;

  @override
  Future<void> executeOn(WidgetRef ref) async {
    final workspace = ref.read(realmEditingProvider(link.scope));
    bool canMutate() => ref.context.mounted && workspace.canChange;
    if (!canMutate()) return;
    final document = workspace.document;
    final chosen = await showReferencePicker<AuthoringResourceIdentifier>(
      ref.context,
      searchHint: "Search entries to put on this link",
      candidates: [
        for (final MapEntry(key: id, value: record)
            in document.resources.entries)
          if (document.leadsFrom(id))
            ReferencePickerCandidate(
              id: id.value,
              value: AuthoringResourceIdentifier.inScope(link.scope, id),
              label: document.nameOf(id),
              // Creators also know it by its exact name.
              searchText: document.catalog.appearanceOf(record).label,
              disabledReason: document.whyNotOnLink(id, link.location),
            ),
      ],
    );
    if (chosen == null || !canMutate()) return;
    await DropOffer.putOnLink(location: link.location).run(
      ref,
      ResourceDrag.forSelection(primary: chosen, selection: const []),
      canMutate: canMutate,
    );
  }

  @override
  MenuItem menuItem(WidgetRef ref) => MenuItem(
    label: name,
    icon: const Icon(Icons.add_rounded),
    onPressed: () => executeOn(ref),
  );

  @override
  Widget inspectorButton(List<Selectable> selection) => Consumer(
    builder: (context, ref, _) => Tooltip(
      message: description,
      child: Button(
        label: name,
        icon: const Icon(Icons.add_rounded),
        strength: ButtonStrength.plain,
        size: ButtonSize.small,
        onPressed: () => executeOn(ref),
      ),
    ),
  );
}
