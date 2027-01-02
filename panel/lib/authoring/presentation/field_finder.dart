import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Every field of [resource] with what is in it, in the order of the inspector.
/// The name is left out, since the header shows it.
List<FieldPlace> findableFields(
  AuthoringDocument document,
  skir.ResourceId resource,
) {
  final record = document.resource(resource);
  if (record == null) return const [];
  final catalog = document.catalog;
  final order = [
    for (final field in catalog.fieldsInReadingOrder(record.configuration))
      field.template.key,
  ];
  final title = catalog.nameFieldOf(record.configuration);
  final fields = catalog
      .fieldsInEffect(record)
      .where((field) => editorRootPath.field(field.name) != title)
      .sortedBy<num>((field) {
        final at = order.indexOf(field.name);
        return at < 0 ? order.length : at;
      });
  return placesIn(fields);
}

/// Asks for a field of [resource] by its name or by what is in it, and brings
/// the keyboard there. Folded parts around it open.
Future<void> findField(
  BuildContext context,
  WidgetRef ref, {
  required AuthoringScope scope,
  required skir.ResourceId resource,
}) async {
  final document = ref.read(realmEditingProvider(scope)).document;
  final reveal = ref.read(realmLocationRevealProvider(scope));
  final found = await showReferencePicker<skir.ValueLocation>(
    context,
    title: "Fields",
    searchHint: "Search a field or what is in it",
    candidates: [
      for (final place in findableFields(document, resource))
        () {
          final at = skir.ValueLocation(resource: resource, path: place.path);
          return ReferencePickerCandidate(
            id: place.path.diagnosticLabel,
            value: at,
            label: place.names.map((name) => name.sentenceCase()).join(", "),
            description: place.value
                .describe(document, type: document.typeAt(at))
                .split("\n")
                .first,
          );
        }(),
    ],
    rowBuilder: (row) => SearchResultRow(
      row: row,
      density: SearchResultDensity.row,
      leading: const Icon(Icons.short_text_rounded),
      title: row.result.title,
      footer: SearchResultDescription(description: row.result.subtitle ?? ""),
    ),
  );
  if (found != null) {
    reveal.request(found, presentation: skir.PresentationRole.inspector);
  }
}

/// Offers the key for [findField] wherever the keyboard is on the page, for the
/// one thing that is selected.
class FindFieldShortcut extends ConsumerWidget {
  const FindFieldShortcut({
    required this.enabled,
    required this.child,
    super.key,
  });

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shortcuts = [
      if (ref.watch(selectionProvider).singleOrNull
          case AuthoringResourceIdentifier(:final scope, :final resourceId)
          when enabled)
        ActionShortcut(
          command: SidePanelCommands.findField,
          priority: -1,
          onInvoke: (_) => unawaited(
            findField(context, ref, scope: scope, resource: resourceId),
          ),
        ),
    ];
    return RegisteredActionShortcuts(
      shortcuts: shortcuts,
      child: ActionSet(shortcuts: shortcuts, child: child),
    );
  }
}
