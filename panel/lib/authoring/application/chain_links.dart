import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "chain_links.freezed.dart";

/// A link as a person sees it: where it is stored, and which it is of the links
/// its resource stores to the same target.
@freezed
abstract class StoredLink with _$StoredLink {
  const factory StoredLink({
    required skir.ValueLocation location,
    required skir.ResourceId target,

    /// Its place among the [count] links from the same resource to [target].
    required int index,
    required int count,

    /// Whether the link has a condition, so that it is not always possible.
    required bool conditional,
  }) = _StoredLink;

  const StoredLink._();

  skir.ResourceId get source => location.resource;

  /// What the link is stored in: the innermost item that holds it, or the link
  /// itself when it is in none.
  skir.ValuePath get stored => location.path.innermostItem ?? location.path;

  /// Whether the value at [other] is a part of what this link stores.
  bool holds(skir.ValueLocation other) =>
      other.resource == source && other.path.isAtOrBelow(stored);
}

extension StoredEnd on skir.LinkProjection {
  /// Where one of the two resources stores this link, the first when both do.
  skir.ValueLocation? get storedAt => switch ((firstLocation, secondLocation)) {
    (final path?, _) => skir.ValueLocation(resource: first, path: path),
    (_, final path?) => skir.ValueLocation(resource: second, path: path),
    _ => null,
  };
}

extension StoredLinks on AuthoringDocument {
  /// The link stored at [location], or null when none is any more. What content
  /// names there is no link.
  StoredLink? storedLink(skir.ValueLocation location) =>
      _storedLink(location, _targetsOf(_drawn));

  /// Every link that leads to [target], by the name of where it starts.
  List<StoredLink> storedLinksTo(skir.ResourceId target) {
    final stored = _targetsOf(
      _drawn.where((link) => link.first == target || link.second == target),
    );
    return [
      for (final entry in stored.entries)
        if (entry.value == target) _storedLink(entry.key, stored)!,
    ].sortedBy((link) => nameOf(link.source));
  }

  /// Every link [source] stores.
  List<StoredLink> storedLinksFrom(skir.ResourceId source) {
    final stored = _targetsOf(
      _drawn.where((link) => link.first == source || link.second == source),
    );
    return [
      for (final location in stored.keys)
        if (location.resource == source) _storedLink(location, stored)!,
    ];
  }

  /// The links people make between resources.
  Iterable<skir.LinkProjection> get _drawn {
    final relations = {
      for (final relation in catalog.snapshot.relations)
        if (relation.linksResources) relation.id,
    };
    return links.where((link) => relations.contains(link.contract));
  }

  /// What each of [links] leads to, by where it is stored.
  static Map<skir.ValueLocation, skir.ResourceId> _targetsOf(
    Iterable<skir.LinkProjection> links,
  ) => {
    for (final link in links) ...{
      if (link.firstLocation case final path?)
        skir.ValueLocation(resource: link.first, path: path): link.second,
      if (link.secondLocation case final path?)
        skir.ValueLocation(resource: link.second, path: path): link.first,
    },
  };

  /// The link at [location], where [stored] has every link between the same two
  /// resources.
  StoredLink? _storedLink(
    skir.ValueLocation location,
    Map<skir.ValueLocation, skir.ResourceId> stored,
  ) {
    final target = stored[location];
    if (target == null) return null;
    final beside = [
      for (final entry in stored.entries)
        if (entry.key.resource == location.resource && entry.value == target)
          entry.key,
    ];
    return StoredLink(
      location: location,
      target: target,
      index: beside.indexOf(location),
      count: beside.length,
      conditional: _hasCondition(location),
    );
  }

  /// Where the record of a chain is that holds the link at [location], or null
  /// when that link is not of a chain.
  skir.ValueLocation? chainRecordOf(skir.ValueLocation location) {
    final segments = location.path.segments;
    if (segments.isEmpty) return null;
    final holder = skir.ValueLocation(
      resource: location.resource,
      path: skir.ValuePath(segments: segments.take(segments.length - 1)),
    );
    return switch (read(holder)) {
      PortablePathValue(:final value)
          when catalog.filledFieldOf(value) != null =>
        holder,
      _ => null,
    };
  }

  /// Whether the link at [location] is of a chain and its condition is anything
  /// but always met.
  bool _hasCondition(skir.ValueLocation location) {
    final condition = switch (chainRecordOf(location)) {
      final record? => switch (read(record)) {
        PortablePathValue(:final value) => value.authoredField("condition"),
        PortablePathUnavailable() => null,
      },
      null => null,
    };
    if (condition == null) return false;
    return condition.authoredActualType?.definition != skir.varValueCase ||
        condition.authoredField("value")?.authoredPayload !=
            skir.DataValue.wrapBoolean(true);
  }
}

/// Tells one stored link apart from every other, also from another link of the
/// same resource to the same target.
@freezed
abstract class AuthoringLinkIdentifier extends SelectableIdentifier
    with _$AuthoringLinkIdentifier {
  const factory AuthoringLinkIdentifier({
    required AuthoringScope scope,
    required skir.ValueLocation location,
  }) = _AuthoringLinkIdentifier;

  const AuthoringLinkIdentifier._() : super();

  @override
  String get id =>
      canonicalAuthoredValue(skir.DataValue.wrapValueLocation(location));

  @override
  AsyncValue<Selectable> create(Ref ref) {
    final source = ref.watch(workingAuthoringDocumentProvider(scope));
    if (source.mapUnready<Selectable>() case final pending?) return pending;
    final document = source.requireValue;
    final workspace = ref.watch(realmEditingProvider(scope));
    final commands = ref.watch(authoredResourceCommandsProvider(scope));
    final link = document.storedLink(location);
    if (link == null) {
      return AsyncError(SelectableNotFoundException(this), StackTrace.current);
    }
    return AsyncData(
      AuthoringSelectableLink(
        id: this,
        link: link,
        name: document.labelOf(link),
        workspace: workspace,
        commands: commands,
      ),
    );
  }
}

extension StoredLinkLabel on AuthoringDocument {
  /// What a person reads for [link], which differs between links that connect
  /// the same two resources.
  String labelOf(StoredLink link) =>
      _told(link, "Link from ${nameOf(link.source)} to ${nameOf(link.target)}");

  /// What a person reads for [link] where it is clear what it leads to.
  String originOf(StoredLink link) => _told(link, nameOf(link.source));

  String _told(StoredLink link, String name) => [
    name,
    if (link.count > 1) "${link.index + 1} of ${link.count}",
    if (link.conditional) "with a condition",
  ].join(", ");

  /// The name of [type], with what creators call the types they made.
  String typeUseName(skir.TypeUse type) =>
      catalog.typeUseName(type, nameOf: nameOf);

  /// What a person reads for the resource [id].
  String nameOf(skir.ResourceId id) => switch (resource(id)) {
    final record? => catalog.appearanceOf(record).label,
    null => id.value,
  };
}

/// One link of a resource, inspected and deleted as the whole record that
/// stores it.
final class AuthoringSelectableLink
    extends InspectableSelectable<AuthoringLinkIdentifier> {
  const AuthoringSelectableLink({
    required this.id,
    required this.link,
    required this.name,
    required this.workspace,
    required this.commands,
  });

  @override
  final AuthoringLinkIdentifier id;
  final StoredLink link;
  @override
  final String name;
  final RealmEditing workspace;
  final AuthoredResourceCommands commands;

  @override
  List<SelectionCapability> get capabilities => [
    if (workspace.state.available) DeleteSelectionCapability(onDelete: _delete),
  ];

  void _delete() {
    final result = workspace.edit(
      label: "Delete link",
      apply: (edit) => edit.deleteLink(id.location),
    );
    if (result case EditStageRejected(:final message)) {
      throw StateError(message);
    }
  }

  @override
  InspectionContent buildInspection(InspectionBindingScope owners) =>
      InspectionContent(
        body: Consumer(
          key: ValueKey(id),
          builder: (context, ref, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: context.spacing.space3,
            children: [
              SectionTitle(title: name),
              AuthoredResourceInspection(
                resource: link.source,
                part: link.stored,
                workspace: workspace,
                commands: commands,
                routedResource: ref.watch(routedResourceProvider(id.scope)),
                openResource: (target) => ref
                    .read(realmSurfaceNavigationProvider)
                    .open(id.scope, target),
              ),
            ],
          ),
        ),
      );
}

extension LinkDeletion on AuthoringEdit {
  /// Deletes the link at [location] with the item that stores it. A link that
  /// is an item or a field itself is only cleared, with its counterpart.
  void deleteLink(skir.ValueLocation location) {
    final link = switch (read(location)) {
      PortablePathValue(:final value) => value.authoredLink,
      PortablePathUnavailable() => null,
    };
    if (link == null) throw StateError("The link is no longer there");
    final item = location.path.innermostItem;
    if (item == null || item == location.path) {
      disconnect(
        skir.LinkOccurrence(
          id: skir.LinkOccurrenceId(
            endpoint: link.endpoint,
            location: location,
          ),
          source: location.resource,
          target: link.target,
        ),
      );
      return;
    }
    final removed = remove(
      skir.ValueLocation(
        resource: location.resource,
        path: skir.ValuePath(
          segments: item.segments.take(item.segments.length - 1),
        ),
      ),
      (item.segments.last as skir.PathSegment_itemWrapper).value.id,
    );
    if (removed case PortablePathUnavailable(:final message)) {
      throw StateError(message);
    }
  }
}
