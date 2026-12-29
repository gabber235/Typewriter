import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "resource_shelf.g.dart";

/// The members of [resource] when its workspace shows them as cards, such as
/// the books of the library, or null when it shows something else.
@riverpod
skir.ValueLocation? shelfOf(
  Ref ref,
  AuthoringScope scope,
  skir.ResourceId resource,
) => ref.watch(
  workingAuthoringDocumentProvider(scope).select((document) {
    final value = document.value;
    final record = value?.resource(resource);
    if (value == null || record == null) return null;
    final selected = value.catalog.selectPresentation(
      record.configuration,
      skir.PresentationRole.workspace,
    );
    if (selected is! SelectedEditorPresentation) return null;
    final resources = selected.material.layout.onlyResources;
    if (resources?.layout is! skir.ResourcesLayout_gridWrapper) return null;
    final path = resources!.control.binding.path;
    return value.catalog.owningFieldAt(record.configuration, path) == null
        ? null
        : skir.ValueLocation(resource: resource, path: path);
  }),
);

/// How the cards of a shelf stand.
enum ShelfOrder {
  placed("Your order"),
  opened("Opened last"),
  named("Name"),
  biggest("Most pages");

  const ShelfOrder(this.label);

  final String label;
}

/// How a person last put the cards of [resource] in order on this device.
@riverpod
class ShelfSort extends _$ShelfSort {
  static String storageKey(AuthoringScope scope, skir.ResourceId resource) =>
      "shelf_order:${scope.realmId.id}:${resource.value}";

  @override
  ShelfOrder build(AuthoringScope scope, skir.ResourceId resource) {
    final saved = ref
        .watch(deviceStorageProvider)
        .getItem(storageKey(scope, resource));
    return ShelfOrder.values.firstWhereOrNull((it) => it.name == saved) ??
        ShelfOrder.placed;
  }

  void choose(ShelfOrder order) {
    state = order;
    ref
        .read(deviceStorageProvider)
        .setItem(storageKey(scope, resource), order.name);
  }
}

/// Finds and sorts the cards of [cards], the workspace of [owner].
class ResourceShelf extends HookConsumerWidget {
  const ResourceShelf({
    required this.scope,
    required this.owner,
    required this.cards,
    super.key,
  });

  final AuthoringScope scope;
  final skir.ValueLocation owner;
  final Widget cards;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = useTextEditingController();
    useListenable(query);
    final tag = useState<skir.ResourceId?>(null);
    final sort = shelfSortProvider(scope, owner.resource);
    final order = ref.watch(sort);
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    if (document == null) return cards;
    final members = _targetsAt(document, owner.resource, owner.path);
    if (members.isEmpty) return cards;

    final recent = {
      for (final place in ref.watch(recentPlacesProvider(scope)))
        place.resource: place.at,
    };
    final tagged = {
      for (final id in members) id: _targetsAt(document, id, _tags).toSet(),
    };
    final tags = {for (final own in tagged.values) ...own};
    final chosen = tags.contains(tag.value) ? tag.value : null;
    final words = outlineWords(query.text);
    skir.ResourceAppearance? lookOf(skir.ResourceId id) =>
        switch (document.resource(id)) {
          final record? => document.catalog.appearanceOf(record),
          null => null,
        };
    String nameOf(skir.ResourceId id) => lookOf(id)?.name ?? "";
    bool shows(skir.ResourceId id) {
      final look = lookOf(id);
      return [
            look?.name ?? "",
            look?.label ?? "",
          ].any((name) => words.every(name.toLowerCase().contains)) &&
          (chosen == null || tagged[id]!.contains(chosen));
    }

    final shown = members.where(shows).toSet();
    DateTime openedAt(skir.ResourceId id) =>
        document.openedAt(id, recent) ?? DateTime.fromMillisecondsSinceEpoch(0);
    final compare = switch (order) {
      ShelfOrder.placed => null,
      ShelfOrder.opened => (skir.ResourceId a, skir.ResourceId b) => openedAt(
        b,
      ).compareTo(openedAt(a)),
      ShelfOrder.named => (skir.ResourceId a, skir.ResourceId b) => nameOf(
        a,
      ).toLowerCase().compareTo(nameOf(b).toLowerCase()),
      ShelfOrder.biggest => (
        skir.ResourceId a,
        skir.ResourceId b,
      ) => document.ownedBy(b).length.compareTo(document.ownedBy(a).length),
    };

    void showAll() {
      query.clear();
      tag.value = null;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        // A few cards are found faster by looking.
        if (members.length > 5)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: context.spacing.space3),
            child: Wrap(
              spacing: context.spacing.space2,
              runSpacing: context.spacing.space2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 240,
                  child: EditorTextField(
                    controller: query,
                    semanticLabel: "Find here",
                    look: FieldLook(
                      hint: "Find here",
                      leading: const Icon(Icons.search_rounded),
                      shape: const FieldShape(compact: true),
                      trailing: [
                        if (query.text.isNotEmpty)
                          Button.icon(
                            label: "Clear",
                            icon: const Icon(Icons.close_rounded),
                            size: ButtonSize.small,
                            onPressed: query.clear,
                          ),
                      ],
                    ),
                  ),
                ),
                ContextMenuRegion(
                  enableGestures: false,
                  items: [
                    for (final choice in ShelfOrder.values)
                      MenuItem(
                        label: choice.label,
                        checked: choice == order,
                        onPressed: () => ref.read(sort.notifier).choose(choice),
                      ),
                  ],
                  builder: (context, menu, _) => ToggleChip(
                    label: order.label,
                    icon: const Icon(Icons.swap_vert_rounded),
                    tooltip: "Change the order",
                    selected: false,
                    onChanged: (_) => ContextMenuRegion.onPress(menu)(),
                  ),
                ),
                for (final id in tags)
                  ToggleChip(
                    label: nameOf(id),
                    selected: id == chosen,
                    color: switch (document.resource(id)) {
                      final record? =>
                        document.catalog.appearanceOf(record).accentColor,
                      null => null,
                    },
                    onChanged: (on) => tag.value = on ? id : null,
                  ),
              ],
            ),
          ),
        Expanded(
          child: shown.isEmpty
              ? StandIn(
                  title: "Nothing here matches",
                  text: "The search looks at names, and a tag at what has it.",
                  act: TypewriterAct.nothingFound,
                  actions: [Button(label: "Show all", onPressed: showAll)],
                )
              : PortableMemberArrangement(
                  arrange: (all) {
                    final kept = all
                        .where((member) => shown.contains(member.resource))
                        .toList();
                    if (compare != null) {
                      mergeSort(
                        kept,
                        compare: (a, b) => compare(a.resource, b.resource),
                      );
                    }
                    return kept;
                  },
                  child: FadingEdges(
                    child: MediaQuery(
                      // The last card can be read beside the main action.
                      data: MediaQuery.of(context).copyWith(
                        padding: const EdgeInsets.only(
                          bottom: PageAction.roomBelow,
                        ),
                      ),
                      child: cards,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// What the panel can tell about the section [resource] as long as it holds
/// nothing, or null for a section it does not know, such as one of an
/// extension.
@riverpod
FirstDay? firstDayOf(Ref ref, AuthoringScope scope, skir.ResourceId resource) =>
    ref.watch(
      workingAuthoringDocumentProvider(scope).select((document) {
        final value = document.value;
        final section = value?.resource(resource);
        return value == null ||
                section == null ||
                value.ownedBy(resource).isNotEmpty
            ? null
            : FirstDay.of(section.configuration.definition.typeId);
      }),
    );

/// Tells what a section is for the first time somebody comes there.
enum FirstDay {
  library(
    declared: "c52850c175584f289e0b708b90a96ea3",
    title: "Every story starts with a book",
    text:
        "A book holds one story, such as a quest line or a town. Its pages "
        "hold what happens, and chapters keep long stories in order.",
  ),
  tags(
    declared: "4d46660b0c0b4e009628ff28953a086e",
    title: "Tags bring together what belongs together",
    text:
        "Give books a tag such as Quest or Winter event, and find them all "
        "at once. A tag can stand under other tags, so a big idea can hold "
        "smaller ones.",
  ),
  configurations(
    declared: "2bd7642ebd064a4eb7688868019e8d59",
    title: "Settle it once instead of everywhere",
    text:
        "A configuration holds settings for the whole realm, or only for the "
        "parts you choose. Change it here, and everything it is for follows.",
  );

  const FirstDay({
    required this.declared,
    required this.title,
    required this.text,
  });

  /// Knows a section by its type and not by its name, which an extension may
  /// use for something else.
  static FirstDay? of(skir.TypeId section) => switch (section) {
    skir.TypeId_declaredWrapper(:final value) => values.firstWhereOrNull(
      (it) => it.declared == value.value,
    ),
    _ => null,
  };

  /// The declared id of the type of the section.
  final String declared;
  final String title;
  final String text;
}

/// Shows [day] on a section that holds nothing. The main action of the page, if
/// it has one, starts the first.
class FirstDayView extends StatelessWidget {
  const FirstDayView(this.day, {super.key});

  final FirstDay day;

  @override
  Widget build(BuildContext context) =>
      StandIn(title: day.title, text: day.text, act: TypewriterAct.greeting);
}

/// The field that holds the tags of a book.
final _tags = editorRootPath.field("tags");

/// What the links at [path] of [resource] lead to and still exists.
List<skir.ResourceId> _targetsAt(
  AuthoringDocument document,
  skir.ResourceId resource,
  skir.ValuePath path,
) => switch (document.resource(resource)?.readAt(path)) {
  PortablePathValue(:final value) => [
    for (final item in value.authoredItems ?? const <skir.ListItem>[])
      if (item.value.authoredLink?.target.resource case final target?
          when document.entry(target) != null)
        target,
  ],
  _ => const [],
};
