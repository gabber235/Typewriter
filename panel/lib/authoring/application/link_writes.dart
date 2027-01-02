import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "link_writes.freezed.dart";

/// Link facts the panel can decide locally, without a round trip.
extension LinkFacts on AuthoringDocument {
  /// The items a link is added as at [location], or null when that is not a
  /// collection whose items hold one link each.
  LinkItems? linkItemsAt(skir.ValueLocation location) {
    final record = resource(location.resource);
    if (record == null) return null;
    final item = catalog.collectionItemType(
      catalog.valueTypeAt(
        record.configuration,
        location.path,
        value: skir.DataValue.createRecord(fields: record.fields),
      ),
    );
    return catalog.linkItemsOf(item);
  }

  /// The resources linked at or below [location].
  Set<skir.ResourceId> linkedAt(skir.ValueLocation location) => {
    for (final link in links)
      if (link.first == location.resource &&
          (link.firstLocation?.isAtOrBelow(location.path) ?? false))
        link.second
      else if (link.second == location.resource &&
          (link.secondLocation?.isAtOrBelow(location.path) ?? false))
        link.first,
  };

  /// Whether every one of [subjects] can be linked at [location] with its
  /// declared counterpart. A single value field takes one resource, and a
  /// resource owned elsewhere is not linked (moving between owners is an
  /// operation). An already linked resource is linked again only by items that
  /// say more than where their link leads.
  bool canLinkAll(skir.ValueLocation location, List<skir.ResourceId> subjects) {
    if (subjects.isEmpty || subjects.contains(location.resource)) return false;
    final items = linkItemsAt(location);
    if (items == null && subjects.length != 1) return false;
    final linked = linkedAt(location);
    final source =
        items?.linkIn(location, skir.ItemId(value: "panel:drop:probe")) ??
        location;
    for (final subject in subjects) {
      if (items?.record == null && linked.contains(subject)) return false;
      final choice = automaticLink(this, catalog, source, subject);
      if (choice == null) return false;
      if (_ownsTarget(choice.plan) &&
          (relations.parents[subject]?.isNotEmpty ?? false)) {
        return false;
      }
    }
    return true;
  }
}

/// Whether linking through [plan] makes its source the owner of the target.
bool _ownsTarget(PortableLinkPlan plan) {
  final relation = plan.relation;
  if (!relation.ownsResources) return false;
  final firstOwns = relation.first.cardinality == skir.EndpointCardinality.one;
  return (plan.source.id.endpoint == relation.first.id) == firstOwns;
}

/// A link plan and target that link [target] at [source] with its declared
/// counterpart, or null when the link needs an explicit choice.
({PortableLinkPlan plan, PortableLinkTargetChoice target})? automaticLink(
  PortableAuthoringView view,
  CheckedEditorCatalog catalog,
  skir.ValueLocation source,
  skir.ResourceId target,
) {
  final plans = view.linkPlans(
    catalog: catalog,
    source: source,
    among: [target],
  );
  if (plans is! PortableLinkPlanReady) return null;
  final matches = [
    for (final plan in plans.plans)
      for (final choice in plan.targets)
        if (choice.resource == target &&
            choice.automaticCounterpart &&
            choice.disabledReason == null)
          (plan: plan, target: choice),
  ];
  return matches.length == 1 ? matches.single : null;
}

extension CollectionItems on skir.ValueLocation {
  /// The innermost item that holds what is here, and its collection.
  ({skir.ValueLocation collection, skir.ItemId id})? get itemAround {
    final segments = path.segments.toList();
    final at = segments.lastIndexWhere(
      (it) => it is skir.PathSegment_itemWrapper,
    );
    return at < 0
        ? null
        : (
            collection: skir.ValueLocation(
              resource: resource,
              path: skir.ValuePath(segments: segments.sublist(0, at)),
            ),
            id: (segments[at] as skir.PathSegment_itemWrapper).value.id,
          );
  }

  /// Where [id] is in the collection here.
  skir.ValueLocation item(skir.ItemId id) =>
      skir.ValueLocation(resource: resource, path: path.item(id));
}

/// How the items of one collection hold a link: each item at [link] below it.
/// Items that are more than a link are of the type [record].
@freezed
abstract class LinkItems with _$LinkItems {
  const factory LinkItems({
    required skir.ValuePath link,
    required skir.TypeSelection? record,
  }) = _LinkItems;

  const LinkItems._();

  /// Where the item [id] of [collection] holds its link.
  skir.ValueLocation linkIn(skir.ValueLocation collection, skir.ItemId id) =>
      skir.ValueLocation(
        resource: collection.resource,
        path: collection.path.item(id).followedBy(link),
      );
}

extension LinkItemTypes on CheckedEditorCatalog {
  /// How items of the type [item] hold a link, or null when they do not hold
  /// one each.
  LinkItems? linkItemsOf(skir.TypeUse? item) {
    final link = onlyReferenceIn(item);
    if (link == null) return null;
    return LinkItems(
      link: link,
      record: link.segments.isEmpty ? null : selectionOfUse(namedUse(item)!),
    );
  }
}

/// A new item for a dropped link: what the Realm was asked to prepare, and what
/// it prepared.
@freezed
abstract class PreparedLinkItem with _$PreparedLinkItem {
  const factory PreparedLinkItem({
    required skir.ValuePreparationRequest request,
    required skir.PreparedValue prepared,
  }) = _PreparedLinkItem;
}

extension LinkItemStarts on AuthoringDocument {
  /// What a new item of the collection at [location] starts as, when its items
  /// are more than a link.
  Future<PreparedLinkItem?> startOfLinkItem(
    skir.ValueLocation location,
    Future<skir.PreparedValue> Function(skir.ValuePreparationRequest request)
    prepareValue,
  ) async {
    final record = linkItemsAt(location)?.record;
    return record == null ? null : startOfLinkRecord(record, prepareValue);
  }

  /// What the item around the link at [link] starts as, when that is not there
  /// yet and holds more than the link.
  Future<PreparedLinkItem?> startOfItemAround(
    skir.ValueLocation link,
    Future<skir.PreparedValue> Function(skir.ValuePreparationRequest request)?
    prepareValue,
  ) async {
    final around = link.itemAround;
    if (around == null || prepareValue == null) return null;
    final there = resource(link.resource)
        ?.readAt(around.collection.item(around.id).path);
    return there is PortablePathValue
        ? null
        : startOfLinkItem(around.collection, prepareValue);
  }

  /// What a new item of the type [record] starts as.
  Future<PreparedLinkItem> startOfLinkRecord(
    skir.TypeSelection record,
    Future<skir.PreparedValue> Function(skir.ValuePreparationRequest request)
    prepareValue,
  ) async {
    final request = skir.ValuePreparationRequest(
      catalog: generation,
      target: skir.PreparationTarget.wrapRecord(record),
      suppliedValue: skir.DataValue.createRecord(fields: const []),
    );
    return PreparedLinkItem(
      request: request,
      prepared: await prepareValue(request),
    );
  }
}

extension ResourceDropEdits on AuthoringEdit {
  /// Links every one of [subjects] at [location] with its declared
  /// counterpart, then places graph members around [anchor], in grid units.
  /// [item] is what each link is added as where the items of [location] are
  /// more than a link. Returns where each new link is stored.
  List<skir.ValueLocation> linkDropped(
    skir.ValueLocation location,
    List<skir.ResourceId> subjects, {
    Offset? anchor,
    PreparedLinkItem? item,
  }) {
    final checked =
        catalog ?? (throw StateError("The editor catalog is unavailable"));
    final document = toDocument();
    final items = document.linkItemsAt(location);
    if (items == null && subjects.length != 1) {
      throw StateError("This field links one resource");
    }
    final occupants = document.linkedAt(location);
    final stored = <skir.ValueLocation>[];
    for (final subject in subjects) {
      final id = skir.ItemId(value: "panel:link:${const Uuid().v4()}");
      if (items?.record != null) _insertLinkItem(location, id, item);
      final source = items?.linkIn(location, id) ?? location;
      stored.add(source);
      final link =
          automaticLink(this, checked, source, subject) ??
          (throw StateError("The resource cannot be linked here"));
      applyResolvedReference(
        resolveReference(
          catalog: checked,
          plan: link.plan,
          target: link.target,
        ),
      );
    }
    if (anchor != null) {
      placeGraphMembers(subjects, occupants, anchor, exact: true);
    }
    return stored;
  }

  /// Adds the item around the link at [link] to its collection as [start].
  void insertItemAround(skir.ValueLocation link, PreparedLinkItem start) {
    final (:collection, :id) = link.itemAround!;
    _insertLinkItem(collection, id, start);
  }

  /// Places the graph members among [subjects] around [anchor], in grid units,
  /// clear of the graph members among [occupants]. An [exact] anchor is a place
  /// a person saw already, so it counts whatever stands there.
  void placeGraphMembers(
    Iterable<skir.ResourceId> subjects,
    Iterable<skir.ResourceId> occupants,
    Offset anchor, {
    bool exact = false,
  }) {
    final checked =
        catalog ?? (throw StateError("The editor catalog is unavailable"));
    final moving = [
      for (final subject in subjects)
        if (resource(subject)?.graphRect(checked) case final rect?)
          (subject, rect),
    ];
    if (moving.isEmpty) return;
    final placed = const GraphIncrementalPlacer().placeGroup(
      obstacles: exact ? const [] : obstaclesFor(subjects, among: occupants),
      group: [for (final (_, rect) in moving) rect],
      anchor: anchor,
    );
    for (var index = 0; index < moving.length; index++) {
      moveGraphPlacement(moving[index].$1, placed[index].x, placed[index].y);
    }
  }

  void _insertLinkItem(
    skir.ValueLocation collection,
    skir.ItemId id,
    PreparedLinkItem? item,
  ) {
    if (item == null) throw StateError("The link item was not prepared");
    final last = switch (read(collection)) {
      PortablePathValue(:final value) => value.authoredItems?.lastOrNull?.id,
      PortablePathUnavailable() => null,
    };
    final inserted = insertPrepared(
      collection,
      last,
      id,
      item.request,
      item.prepared,
    );
    if (inserted case PortablePathUnavailable(:final message)) {
      throw StateError(message);
    }
  }
}
