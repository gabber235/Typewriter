import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Says what the inspector is about: the icon and name of one resource, what it
/// is and where it lives, or how many resources of which kind are chosen.
///
/// The name is changed right here, so the fields below leave it out. Whatever is
/// wrong is counted, and pressing the count goes through it one by one.
class ResourceInspectionHeader extends ConsumerWidget {
  const ResourceInspectionHeader({
    required this.scope,
    required this.resources,
    super.key,
  });

  final AuthoringScope scope;
  final List<skir.ResourceId> resources;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final document = ref.watchDocument(scope).value;
    if (document == null) return const SizedBox.shrink();
    // One that somebody deleted leaves the selection only after this frame.
    final found = [
      for (final resource in resources)
        if (document.entries.containsKey(resource)) resource,
    ];
    return switch (found) {
      [] => const SizedBox.shrink(),
      [final only] => _OneTitle(
        scope: scope,
        resource: only,
        document: document,
      ),
      _ => _SeveralTitle(
        resources: found,
        document: document,
        problems: _ProblemCount(scope: scope, resources: found),
      ),
    };
  }
}

class _OneTitle extends HookConsumerWidget {
  const _OneTitle({
    required this.scope,
    required this.resource,
    required this.document,
  });

  final AuthoringScope scope;
  final skir.ResourceId resource;
  final AuthoringDocument document;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = document.catalog;
    final appearance = document.appearanceOf(resource)!;
    final configuration = document.configurationOf(resource)!;
    final field = catalog.nameFieldOf(configuration);
    final named = field == null
        ? null
        : skir.ValueLocation(resource: resource, path: field);
    final name = named == null
        ? null
        : switch (document.read(named)) {
            PortablePathValue(:final value) => value.authoredString,
            _ => null,
          };
    // The resource whose name a person is about to give. Until typing ends, a
    // name that is missing is not wrong yet.
    final naming = useState<skir.ResourceId?>(null);
    final unjudged = naming.value == resource ? named : null;
    final nameProblems = [
      if (named != null && unjudged == null)
        ...?ref
            .watch(
              resourceIssuesProvider(scope)
                  .select((issues) => issues.value?.within([resource])),
            )
            ?.currentFor(resource)
            .where((issue) => issue.locations.contains(named))
            .map((issue) => issue.diagnostic),
    ];
    // What a name would do for it, for as long as it has none.
    final nameless = name == null || name.trim().isNotEmpty
        ? null
        : switch (field?.segments.singleOrNull) {
            skir.PathSegment_fieldWrapper(:final value) => catalog.fieldText(
              configuration,
              value.name,
              (it) => it.description,
            ),
            _ => null,
          };
    final workspace = ref.watch(realmEditingProvider(scope));
    final owner = document.relations.parents[resource]?.singleOrNull;
    final around = owner == null ? null : document.appearanceOf(owner);
    return InspectionTop(
      accent: appearance.accentColor,
      title: InspectionTitle.custom(
        picture: InspectionPicture(
          icon: ResourceIcon(icon: appearance.icon),
          color: appearance.accentColor,
        ),
        end: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ProblemCount(
              scope: scope,
              resources: [resource],
              unjudged: unjudged,
            ),
            const InspectorOperations.menu(),
          ],
        ),
        title: field == null || name == null
            ? InspectionName(appearance.name)
            : PortableLocationRevealScope(
                presentation: skir.PresentationRole.inspector,
                controller: ref.watch(realmLocationRevealProvider(scope)),
                child: PortableLocationTarget(
                  location: named,
                  child: NotificationListener<AwaitsFirstLetter>(
                    onNotification: (field) {
                      naming.value = field.waits ? resource : null;
                      return true;
                    },
                    child: NameField(
                      key: ValueKey(resource),
                      name: name,
                      mark: nameProblems.isEmpty
                          ? null
                          : nameProblems.areSevere
                          ? context.colors.danger
                          : context.colors.warning,
                      onTyping: (typed) =>
                          naming.value = typed == null || typed.trim().isEmpty
                          ? null
                          : resource,
                      onRenamed: (name) => workspace.edit(
                        label: "Rename",
                        apply: (edit) => edit.set(
                          named!,
                          skir.DataValue.wrapStringValue(name),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
        below: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PortableDiagnosticMessages(diagnostics: nameProblems),
            if (nameless case final text? when nameProblems.isEmpty)
              Text(
                text,
                style: context.theme.textTheme.bodySmall?.copyWith(
                  color: Surface.secondaryForegroundOf(context),
                ),
              ),
            _KindAndPlace(
              kind: catalog.kindInWords(configuration),
              place: around?.name,
              onPlace: owner == null
                  ? null
                  : () => unawaited(
                      ref
                          .read(realmSurfaceNavigationProvider)
                          .open(scope, owner),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What it is, and where it lives, which a person can go to.
class _KindAndPlace extends StatelessWidget {
  const _KindAndPlace({
    required this.kind,
    required this.place,
    required this.onPlace,
  });

  final String kind;
  final String? place;
  final VoidCallback? onPlace;

  @override
  Widget build(BuildContext context) {
    final style = context.theme.textTheme.bodySmall?.copyWith(
      color: Surface.secondaryForegroundOf(context),
    );
    return Wrap(
      children: [
        Text(place == null ? kind : "$kind in ", style: style),
        if (place case final place?)
          Pressable(
            onPressed: onPlace,
            tooltip: "Go to $place",
            radius: 4,
            child: Text(
              place,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style?.copyWith(
                color: Surface.foregroundOf(context),
                fontVariations: const [FontVariation.weight(600)],
              ),
            ),
          ),
      ],
    );
  }
}

class _SeveralTitle extends StatelessWidget {
  const _SeveralTitle({
    required this.resources,
    required this.document,
    required this.problems,
  });

  final Widget problems;
  final List<skir.ResourceId> resources;
  final AuthoringDocument document;

  @override
  Widget build(BuildContext context) {
    final kinds = <String, int>{};
    for (final resource in resources) {
      final kind = document.catalog.kindInWords(
        document.configurationOf(resource)!,
      );
      kinds[kind] = (kinds[kind] ?? 0) + 1;
    }
    final looks = [
      for (final resource in resources) document.appearanceOf(resource)!,
    ];
    final same = looks.every((look) => look.icon == looks.first.icon);
    final accent = looks.every((look) => look.accent == looks.first.accent)
        ? looks.first.accentColor
        : context.colors.contentSecondary;
    return InspectionTop(
      accent: accent,
      title: InspectionTitle.custom(
        picture: InspectionPicture(
          icon: same
              ? ResourceIcon(icon: looks.first.icon)
              : const Icon(Icons.layers_rounded),
          color: accent,
        ),
        title: InspectionName("${resources.length} selected"),
        end: problems,
        below: Text(
          kinds.length == 1
              ? kinds.keys.single
              : [
                  for (final MapEntry(key: kind, value: count) in kinds.entries)
                    "$count ${kind.toLowerCase()}",
                ].spoken,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// How much is wrong here, beside the name so that nothing below moves when a
/// problem comes or goes. Without a problem it takes no room.
class _ProblemCount extends HookConsumerWidget {
  const _ProblemCount({
    required this.scope,
    required this.resources,
    this.unjudged,
  });

  /// A place that is not judged yet, so what is wrong there does not count.
  final skir.ValueLocation? unjudged;

  final AuthoringScope scope;
  final List<skir.ResourceId> resources;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final issues = ref.watch(
      resourceIssuesProvider(scope)
          .select((issues) => issues.value?.within(resources)),
    );
    final wrong = {
      for (final resource in resources)
        ...?issues
            ?.currentFor(resource)
            .where((issue) => !issue.locations.contains(unjudged)),
    };
    final errors = wrong.any(
      (issue) => issue.diagnostic.severity == skir.DiagnosticSeverity.error,
    );
    final places = {
      for (final issue in wrong)
        ?issue.locations
            .where((at) => resources.contains(at.resource))
            .firstOrNull,
    }.toList();
    // The one a person went to last, so the next press goes on from there even
    // when they solved it.
    final went = useRef(-1);
    final said = wrong.length == 1 ? "1 problem" : "${wrong.length} problems";
    return ChangingSize(
      duration: const Duration(milliseconds: 200),
      alignment: AlignmentDirectional.centerEnd,
      child: wrong.isEmpty
          ? const SizedBox.shrink()
          : Semantics(
              label: said,
              child: Button(
                label: "${wrong.length}",
                tooltip: places.length == 1
                    ? "$said. Go to it"
                    : "$said. Go to the next one",
                size: ButtonSize.small,
                icon: ProblemSign(severe: errors, size: 16),
                onPressed: places.isEmpty
                    ? null
                    : () {
                        went.value = (went.value + 1) % places.length;
                        ref
                            .read(realmLocationRevealProvider(scope))
                            .request(
                              places[went.value],
                              presentation: skir.PresentationRole.inspector,
                            );
                      },
              ),
            ),
    );
  }
}

extension on CheckedEditorCatalog {
  /// What a creator calls a resource of [selection].
  String kindInWords(skir.TypeSelection selection) =>
      (selectionDisplay(selection)?.name.nullIfEmpty ??
              typeSelectionName(selection))
          .sentenceCase();
}
