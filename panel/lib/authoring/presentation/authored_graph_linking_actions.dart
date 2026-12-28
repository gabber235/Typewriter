import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

/// Draws, leads and cuts links on the canvas of one page. Every change is one
/// edit, so one undo takes it back.
final class AuthoredGraphLinking implements GraphLinking {
  AuthoredGraphLinking({
    required this.ref,
    required this.scope,
    required this.page,
    required this.members,
    required this.edges,
    required this.canMutate,
  });

  final WidgetRef ref;
  final AuthoringScope scope;

  /// The field that owns what stands on the canvas.
  final skir.ValueLocation page;
  final Set<skir.ResourceId> members;
  final Map<String, PortableResourceEdge> edges;
  final bool Function() canMutate;

  final _outlets = <GraphIdentifier, List<GraphOutlet>>{};

  RealmEditing get _editing => ref.read(realmEditingProvider(scope));

  static skir.ResourceId _resource(GraphIdentifier id) =>
      skir.ResourceId(value: id.id);

  LinkOutletField? _field(GraphOutlet outlet) => _editing.document
      .linkOutletsOf(_resource(outlet.element))
      .firstWhereOrNull((it) => it.name == outlet.key);

  @override
  List<GraphOutlet> outletsOf(GraphIdentifier element) =>
      _outlets[element] ??= _findOutlets(element);

  List<GraphOutlet> _findOutlets(GraphIdentifier element) {
    if (!canMutate()) return const [];
    final resource = _resource(element);
    // Where it goes when all is well comes first.
    final fields = _editing.document
        .linkOutletsOf(resource)
        .sortedBy<num>((it) => isWayOut(it.name) ? 1 : 0);
    return [
      for (final field in fields)
        GraphOutlet(
          element: element,
          key: field.name,
          label: outletWords(field.name),
          at: outletPlace(field.name, among: fields.map((it) => it.name)),
        ),
    ];
  }

  @override
  GraphOutlet? outletOf(GraphEdge line) {
    final outlet = edges[line.id]?.outlet;
    if (outlet == null) return null;
    return outletsOf(line.source).firstWhereOrNull((it) => it.key == outlet);
  }

  @override
  Set<GraphIdentifier> targetsOf(GraphOutlet outlet) {
    final field = _field(outlet);
    if (field == null) return const {};
    return {
      for (final id in _editing.document.outletTargets(
        _resource(outlet.element),
        field,
        members,
      ))
        GraphIdentifier(id.value),
    };
  }

  @override
  void connect(GraphOutlet outlet, GraphIdentifier target) {
    final field = _field(outlet);
    if (field == null) return;
    _edit(
      "Connect",
      (edit) =>
          edit.linkThrough(_resource(outlet.element), field, _resource(target)),
    );
  }

  @override
  void reroute(GraphEdge line, GraphIdentifier target) {
    final at = edges[line.id]?.at;
    if (at == null) return;
    _edit("Lead a line somewhere else", (edit) {
      edit.lead(at.id.location, _resource(target));
    });
  }

  @override
  void cut(GraphEdge line) {
    final at = edges[line.id]?.at;
    if (at == null) return;
    _edit("Cut a line", (edit) => edit.disconnect(at));
  }

  void _edit(String label, void Function(AuthoringEdit edit) apply) {
    if (!canMutate()) return;
    final result = _editing.edit(label: label, apply: apply);
    if (ref.context.mounted) result.report(ref.context);
  }

  /// Everything new that [field] can lead to and that can stand on the page, by
  /// name.
  List<CreationChoice> _whatFits(LinkOutletField field) {
    final document = _editing.document;
    final catalog = document.catalog;
    final type = switch (field.target) {
      skir.ResourceMatch_definitionWrapper(:final value) => value,
      skir.ResourceMatch_typeWrapper(:final value) => value.definition,
      _ => null,
    };
    if (type == null) return const [];
    final owner = document.resource(page.resource);
    final member = owner == null
        ? null
        : catalog.owningFieldAt(owner.configuration, page.path)?.memberType;
    return catalog
        .concreteCreationChoices(catalog.beginSelection(type))
        .where(
          (choice) =>
              (member == null ||
                  catalog
                      .nominalDefinitions(choice.configuration)
                      .contains(member)) &&
              catalog.resourceCreationTemplate(
                    choice.configuration.definition,
                  ) !=
                  null &&
              catalog.fits(choice.configuration, field.target) !=
                  ResourceFit.no,
        )
        .sortedBy((choice) => choice.label.toLowerCase());
  }

  @override
  Future<void> Function(
    BuildContext context,
    GraphOutlet outlet,
    Offset at, {
    required Offset pointer,
    GraphEdge? into,
  })
  get create => _create;

  Future<void> _create(
    BuildContext context,
    GraphOutlet outlet,
    Offset at, {
    required Offset pointer,
    GraphEdge? into,
  }) async {
    final field = _field(outlet);
    if (field == null || !canMutate()) return;
    final choices = _whatFits(field);
    final choice = choices.length == 1
        ? choices.single
        : await showMenuAt<CreationChoice>(
            context,
            pointer,
            label: "Add nothing",
            builder: (context) => ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: ChoiceMenu(
                searchable: true,
                searchHint: "What comes next?",
                emptyMessage: "Nothing can follow here",
                sections: [
                  ChoiceMenuSection(
                    entries: [
                      for (final choice in choices)
                        ChoiceMenuEntry(
                          label: choice.label,
                          icon: ResourceIcon(
                            icon: choice.display?.icon,
                            color: choice.display?.color.toFlutterColor(),
                            size: 18,
                          ),
                          onSelected: () => Navigator.of(context).pop(choice),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
    // What the person pointed at may be gone by now.
    if (choice == null || !canMutate() || !ref.context.mounted) return;
    final before = into == null ? null : edges[into.id];
    await ref
        .read(resourceCreationProvider(scope))
        .createOwnedResource(
          context: ref.context,
          type: choice.configuration.definition,
          configuration: choice.configuration,
          owner: page,
          also: (edit, created) {
            edit.placeNear(created, at);
            final source = _resource(outlet.element);
            if (before == null) return edit.linkThrough(source, field, created);
            edit.lead(before.at!.id.location, created);
            final next = edit
                .toDocument()
                .linkOutletsOf(created)
                .where((it) => it.name == field.name || it.collection)
                .sortedBy<num>((it) => it.name == field.name ? 0 : 1)
                .firstOrNull;
            // What cannot lead on simply ends there.
            if (next != null) edit.linkThrough(created, next, before.target);
          },
        );
  }
}
