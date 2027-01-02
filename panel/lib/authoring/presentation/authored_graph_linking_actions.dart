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
    final fields = _editing.document.linkOutletsOf(resource);
    return [
      for (final field in fields)
        GraphOutlet(
          element: element,
          key: field.name,
          label: outletWords(field.name),
          at: outletPlace(
            field.name,
            among: [for (final each in fields) each.name],
          ),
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
    final source = _resource(outlet.element);
    final list = field.of(source);
    if (field.items?.record != null) {
      unawaited(_connectStarted(list, _resource(target)));
      return;
    }
    _edit("Connect", (edit) => edit.linkDropped(list, [_resource(target)]));
  }

  /// A link that says more than where it leads starts as the Realm says, and
  /// not as the one before it: what that one asks for is for another target.
  Future<void> _connectStarted(
    skir.ValueLocation list,
    skir.ResourceId target,
  ) async {
    final item = await _startOfLink(list);
    _edit("Connect", (edit) => edit.linkDropped(list, [target], item: item));
  }

  Future<PreparedLinkItem?> _startOfLink(skir.ValueLocation list) =>
      _editing.document.startOfLinkItem(
        list,
        ref.read(authoredResourceCommandsProvider(scope)).prepareValue,
      );

  /// How the links start with which any of [choices] can lead on.
  Future<Map<skir.TypeSelection, PreparedLinkItem>> _startsOf(
    Iterable<CreationChoice> choices,
  ) async {
    final document = _editing.document;
    final catalog = document.catalog;
    final prepare = ref
        .read(authoredResourceCommandsProvider(scope))
        .prepareValue;
    final records = {
      for (final choice in choices)
        for (final field in catalog.fields(choice.configuration))
          ?catalog.linkItemsOf(catalog.collectionItemType(field.type))?.record,
    };
    return Map.fromEntries(
      await Future.wait([
        for (final record in records)
          document
              .startOfLinkRecord(record, prepare)
              .then((start) => MapEntry(record, start)),
      ]),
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
    _edit("Cut a line", (edit) => edit.deleteLink(at.id.location));
  }

  void _edit(String label, void Function(AuthoringEdit edit) apply) {
    if (!canMutate()) return;
    final result = _editing.edit(label: label, apply: apply);
    if (ref.context.mounted) result.report(ref.context);
  }

  @override
  Future<void> Function(
    BuildContext context,
    GraphOutlet outlet,
    Offset at, {
    GraphEdge? into,
  })
  get create => _create;

  Future<void> _create(
    BuildContext context,
    GraphOutlet outlet,
    Offset at, {
    GraphEdge? into,
  }) async {
    final field = _field(outlet);
    if (field == null || !canMutate()) return;
    final source = _resource(outlet.element);
    final before = into == null ? null : edges[into.id];
    final list = field.of(source);
    final start = await _startOfLink(list);
    var starts = const <skir.TypeSelection, PreparedLinkItem>{};
    if (!context.mounted) return;
    final aim = _editing.document.whatFollows(
      field,
      owner: page,
      also: (edit, created) {
        edit.placeNear(created, at);
        if (before == null) {
          edit.linkDropped(list, [created], item: start);
          return;
        }
        final link = before.at!.id.location;
        final document = edit.toDocument();
        if (document.whyNotOnLink(created, link) == null) {
          final ways = document.linkItemsAt(document.waysFrom(created)!)!;
          return edit.putOnLink(link, created, starts[ways.record]);
        }
        edit.lead(link, created);
        final next = document
            .linkOutletsOf(created)
            .where((it) => it.items?.record == null)
            .where((it) => it.name == field.name || it.collection)
            .sortedBy<num>((it) => it.name == field.name ? 0 : 1)
            .firstOrNull;
        // What cannot lead on simply ends there.
        if (next != null) edit.linkDropped(next.of(created), [before.target]);
      },
    );
    if (aim == null) {
      return Teller.of(context).problem("Nothing new can follow here");
    }
    if (before != null) {
      starts = await _startsOf(aim.choices(_editing.document.catalog));
      if (!context.mounted) return;
    }
    await ref.askForResource(context: ref.context, aim: aim);
  }
}

extension NextCreation on WidgetRef {
  /// Creates what comes next through a new link of the collection at [list],
  /// beside what holds that. Null for a collection that does not say what
  /// follows.
  Future<void> Function()? creationInto(
    BuildContext context,
    AuthoringScope scope,
    RealmEditing editing,
    skir.ValueLocation list,
  ) {
    final document = editing.document;
    final source = list.resource;
    final outlet = document
        .linkOutletsOf(source)
        .firstWhereOrNull((it) => it.collection && it.of(source) == list);
    final owner = switch (document.relations.ownerOf(source)) {
      final owner? => document.owningField(owner, source),
      null => null,
    };
    if (outlet == null || owner == null) return null;
    return () async {
      final start = await editing.document.startOfLinkItem(
        list,
        read(authoredResourceCommandsProvider(scope)).prepareValue,
      );
      if (!context.mounted) return;
      final aim = editing.document.whatFollows(
        outlet,
        owner: owner,
        also: (edit, created) => edit
          ..placeAfter(created, source)
          ..linkDropped(list, [created], item: start),
      );
      if (aim == null) {
        return Teller.of(context).problem("Nothing new can follow here");
      }
      await askForResource(context: context, aim: aim);
    };
  }
}
