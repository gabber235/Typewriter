import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Says what the inspector is about: the icon and name of one resource, what it
/// is and where it lives, or how many resources of which kind are chosen.
///
/// The name is changed right here, so the fields below leave it out. Whatever is
/// wrong is counted, and pressing the count goes to the first of it.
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
    final document = ref.watch(workingAuthoringDocumentProvider(scope)).value;
    if (document == null) return const SizedBox.shrink();
    final records = [
      for (final resource in resources) ?document.resource(resource),
    ];
    if (records.isEmpty) return const SizedBox.shrink();
    final problems = _ProblemCount(scope: scope, resources: resources);
    return records.length == 1
        ? _OneTitle(
            scope: scope,
            resource: resources.single,
            record: records.single,
            document: document,
            problems: problems,
          )
        : _SeveralTitle(
            records: records,
            catalog: document.catalog,
            problems: problems,
          );
  }
}

class _OneTitle extends ConsumerWidget {
  const _OneTitle({
    required this.scope,
    required this.resource,
    required this.record,
    required this.document,
    required this.problems,
  });

  final Widget problems;
  final AuthoringScope scope;
  final skir.ResourceId resource;
  final skir.AuthoringRecord record;
  final AuthoringDocument document;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = document.catalog;
    final appearance = catalog.appearanceOf(record);
    final field = catalog.nameFieldOf(record.configuration);
    final name = field == null
        ? null
        : switch (record.effectiveAt(field, catalog)) {
            PortablePathValue(:final value) => value.authoredString,
            _ => null,
          };
    final named = field == null
        ? null
        : skir.ValueLocation(resource: resource, path: field);
    final workspace = ref.watch(realmEditingProvider(scope));
    final owner = document.relations.parents[resource]?.singleOrNull;
    final around = owner == null ? null : document.resource(owner);
    return InspectionTitle.custom(
      picture: InspectionPicture(
        icon: ResourceIcon(icon: appearance.icon),
        color: appearance.accentColor,
      ),
      title: Row(
        spacing: context.spacing.space1,
        children: [
          Expanded(
            child: field == null || name == null
                ? InspectionName(appearance.name)
                : PortableLocationRevealScope(
                    presentation: skir.PresentationRole.inspector,
                    controller: ref.watch(realmLocationRevealProvider(scope)),
                    child: PortableLocationTarget(
                      location: named,
                      child: NameField(
                        key: ValueKey(resource),
                        name: name,
                        hint: name.trim().isEmpty ? appearance.name : null,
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
          problems,
          FindFieldButton(scope: scope, resource: resource, document: document),
        ],
      ),
      below: _KindAndPlace(
        kind: catalog.kindInWords(record.configuration),
        place: around == null ? null : catalog.appearanceOf(around).name,
        onPlace: owner == null
            ? null
            : () => unawaited(
                ref.read(realmSurfaceNavigationProvider).open(scope, owner),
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
    required this.records,
    required this.catalog,
    required this.problems,
  });

  final Widget problems;
  final List<skir.AuthoringRecord> records;
  final CheckedEditorCatalog catalog;

  @override
  Widget build(BuildContext context) {
    final kinds = <String, int>{};
    for (final record in records) {
      final kind = catalog.kindInWords(record.configuration);
      kinds[kind] = (kinds[kind] ?? 0) + 1;
    }
    final looks = [for (final record in records) catalog.appearanceOf(record)];
    final same = looks.every((look) => look.icon == looks.first.icon);
    return InspectionTitle.custom(
      picture: InspectionPicture(
        icon: same
            ? ResourceIcon(icon: looks.first.icon)
            : const Icon(Icons.layers_rounded),
        color: looks.every((look) => look.accent == looks.first.accent)
            ? looks.first.accentColor
            : context.colors.contentSecondary,
      ),
      title: Row(
        spacing: context.spacing.space1,
        children: [
          Expanded(child: InspectionName("${records.length} selected")),
          problems,
        ],
      ),
      below: Text(
        kinds.length == 1
            ? kinds.keys.single
            : [
                for (final MapEntry(key: kind, value: count) in kinds.entries)
                  "$count ${kind.toLowerCase()}",
              ].spoken,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: context.theme.textTheme.bodySmall?.copyWith(
          color: Surface.secondaryForegroundOf(context),
        ),
      ),
    );
  }
}

/// How much is wrong here, beside the name so that nothing below moves when a
/// problem comes or goes. Without a problem it takes no room.
class _ProblemCount extends ConsumerWidget {
  const _ProblemCount({required this.scope, required this.resources});

  final AuthoringScope scope;
  final List<skir.ResourceId> resources;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final issues = ref.watch(resourceIssuesProvider(scope)).value;
    final wrong = {
      for (final resource in resources) ...?issues?.currentFor(resource),
    };
    final errors = wrong.any(
      (issue) => issue.diagnostic.severity == skir.DiagnosticSeverity.error,
    );
    final first = wrong
        .expand((issue) => issue.locations)
        .where((at) => resources.contains(at.resource))
        .firstOrNull;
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
                tooltip: "$said. Go to the first one",
                size: ButtonSize.small,
                icon: Icon(
                  errors
                      ? Icons.error_outline_rounded
                      : Icons.warning_amber_rounded,
                ),
                color: errors ? context.colors.danger : context.colors.warning,
                onPressed: first == null
                    ? null
                    : () => ref
                          .read(realmLocationRevealProvider(scope))
                          .request(
                            first,
                            presentation: skir.PresentationRole.inspector,
                          ),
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
