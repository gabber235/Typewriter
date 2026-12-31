import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "resource_shelf.g.dart";

/// The members of [resource] when its workspace shows all of them as cards,
/// such as the books of the library, or null when it shows something else.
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
    if (resources == null ||
        resources.onlyWithWorkspace ||
        resources.layout is! skir.ResourcesLayout_gridWrapper) {
      return null;
    }
    final path = resources.control.binding.path;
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
  fullest("Fullest");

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
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    if (document == null) return cards;
    final members = _targetsAt(document, owner.resource, owner.path);
    if (members.isEmpty) return cards;
    return _SearchedShelf(
      scope: scope,
      place: SearchPlace(
        owner: owner.resource,
        types: {
          for (final id in members)
            ?document.resource(id)?.configuration.definition,
        },
      ),
      members: members,
      document: document,
      cards: cards,
    );
  }
}

class _SearchedShelf extends HookConsumerWidget {
  const _SearchedShelf({
    required this.scope,
    required this.place,
    required this.members,
    required this.document,
    required this.cards,
  });

  final AuthoringScope scope;
  final SearchPlace place;
  final List<skir.ResourceId> members;
  final AuthoringDocument document;
  final Widget cards;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sort = shelfSortProvider(scope, place.owner);
    final order = ref.watch(sort);
    final compare = _compare(order, ref);
    final arranged = useRef(const <skir.ResourceId>[]);
    final session = useMemoized(() {
      return PaletteSession(
        parent: ProviderScope.containerOf(context, listen: false),
        prompts: PalettePromptHost(() => context),
        onClosed: () => FocusManager.instance.primaryFocus?.unfocus(),
        onToResults: () {
          if (arranged.value.firstOrNull case final first?) {
            SelectableScope.focus(
              AuthoringResourceIdentifier.inScope(scope, first),
            );
          }
        },
      )..push(placeSearchRequest(scope, place));
    }, [scope, place]);
    useEffect(() => session.dispose, [session]);
    final found = useFoundResources(session);
    final shown = arranged.value = [
      for (final id in members)
        if (found == null || found.contains(id)) id,
    ];
    if (compare != null) mergeSort(shown, compare: compare);
    final places = {for (final (at, id) in shown.indexed) id: at};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: context.spacing.space2,
      children: [
        // A few cards are found faster by looking.
        if (members.length > 5)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: context.spacing.space3),
            child: Row(
              spacing: context.spacing.space2,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: PlaceSearchField(session: session),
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
              ],
            ),
          ),
        Expanded(
          child: shown.isEmpty
              ? StandIn(
                  title: "Nothing here matches",
                  text: "Try other words, or look at everything again.",
                  act: TypewriterAct.nothingFound,
                  actions: [
                    Button(label: "Show all", onPressed: session.clear),
                  ],
                )
              : PortableMemberArrangement(
                  arrange: (all) => all
                      .where((member) => places.containsKey(member.resource))
                      .sortedBy<num>((member) => places[member.resource]!),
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

  int Function(skir.ResourceId, skir.ResourceId)? _compare(
    ShelfOrder order,
    WidgetRef ref,
  ) {
    int by<T extends Comparable<Object?>>(
      T Function(skir.ResourceId id) of,
      skir.ResourceId a,
      skir.ResourceId b,
    ) => of(a).compareTo(of(b));
    switch (order) {
      case ShelfOrder.placed:
        return null;
      case ShelfOrder.opened:
        final recent = {
          for (final place in ref.watch(recentPlacesProvider(scope)))
            place.resource: place.at,
        };
        return (a, b) => by<num>(
          (id) => -(document.openedAt(id, recent)?.millisecondsSinceEpoch ?? 0),
          a,
          b,
        );
      case ShelfOrder.named:
        return (a, b) => by<String>(
          (id) => switch (document.resource(id)) {
            final record? =>
              document.catalog.appearanceOf(record).name.toLowerCase(),
            null => "",
          },
          a,
          b,
        );
      case ShelfOrder.fullest:
        return (a, b) => by<num>((id) => -document.ownedBy(id).length, a, b);
    }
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
