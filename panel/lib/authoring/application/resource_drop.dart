import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "resource_drop.freezed.dart";
part "resource_drop.g.dart";

/// The one drag payload every resource item produces: the resource the
/// gesture started on and every resource it carries.
@freezed
abstract class ResourceDrag with _$ResourceDrag implements GraphDragData {
  const factory ResourceDrag({
    required AuthoringScope scope,
    required AuthoringResourceIdentifier primary,
    required List<skir.ResourceId> subjects,

    /// Set when a tree group header is dragged: its members keep their path
    /// below the group when they move into another group.
    DraggedGroup? group,
  }) = _ResourceDrag;

  const ResourceDrag._();

  /// Carries the selection only when the gesture starts on a selected
  /// resource of the same scope; otherwise only [primary].
  factory ResourceDrag.forSelection({
    required AuthoringResourceIdentifier primary,
    required Iterable<SelectableIdentifier> selection,
  }) {
    final selected = selection
        .whereType<AuthoringResourceIdentifier>()
        .where((id) => id.scope == primary.scope)
        .toList(growable: false);
    return ResourceDrag(
      scope: primary.scope,
      primary: primary,
      subjects: selected.contains(primary)
          ? [
              primary.resourceId,
              for (final id in selected)
                if (id != primary) id.resourceId,
            ]
          : [primary.resourceId],
    );
  }

  @override
  GraphIdentifier get graphId => switch (group) {
    final group? => GraphIdentifier("group:${group.path}"),
    null => primary.graphId,
  };
}

/// What a person drags right now, wherever they took it, so that what takes it
/// can show itself. Another page can open under it.
@Riverpod(keepAlive: true)
class ResourceInHand extends _$ResourceInHand {
  ProviderSubscription<Object?>? _candidates;
  GraphDragPayload<ResourceDrag>? _held;

  @override
  GraphDragPayload<ResourceDrag>? build() {
    ref.onDispose(_forget);
    return null;
  }

  /// A person took [drag]. A hand holds one thing, so the one before ends. What
  /// it can do is asked once, through [from], and kept as long as it is held.
  void take(
    GraphDragPayload<ResourceDrag> drag, {
    required ProviderContainer from,
  }) {
    final before = _held;
    _forget();
    before?.retire();
    _candidates = from.listen(dropCandidatesProvider(drag.value), (_, _) {});
    state = _held = drag..addListener(_changed);
  }

  void _changed() {
    if (_held?.isDragging ?? false) return;
    _forget();
    state = null;
  }

  void _forget() {
    _held?.removeListener(_changed);
    _held = null;
    _candidates?.close();
    _candidates = null;
  }
}

/// A dragged tree group: the hierarchy path field its members are grouped by
/// and the group's path.
@freezed
abstract class DraggedGroup with _$DraggedGroup {
  const factory DraggedGroup({
    required skir.ValuePath field,
    required String path,
  }) = _DraggedGroup;
}

/// Where a dragged resource is released.
@freezed
sealed class DropDestination with _$DropDestination {
  /// A resource item, breadcrumb or inspector heading. A graph canvas also
  /// offers its own resource, with the pointer as [anchor] for operations
  /// that place graph members.
  const factory DropDestination.resource(skir.ResourceId id, {Offset? anchor}) =
      ResourceDestination;

  /// An inspector link control or a graph canvas: writes the link directly,
  /// validated by the planner. A canvas places linked graph members at
  /// [anchor], in grid units.
  const factory DropDestination.linkField(
    skir.ValueLocation location, {
    Offset? anchor,
  }) = LinkFieldDestination;

  /// A link of a chain: puts the dragged entry between its two ends.
  const factory DropDestination.chainLink(skir.ValueLocation location) =
      ChainLinkDestination;

  /// A tree group header: rewrites the grouped path field of every dragged
  /// resource.
  const factory DropDestination.regroup(skir.ValuePath field, String value) =
      RegroupDestination;
}

/// Candidates for one drag, indexed by operation.
@freezed
abstract class DropCandidateIndex with _$DropCandidateIndex {
  const factory DropCandidateIndex({
    required ResourceDrag drag,
    required Map<skir.ResourceOperationId, skir.DropCandidates> byOperation,
  }) = _DropCandidateIndex;

  const DropCandidateIndex._();

  List<skir.ResourceId> get subjects => drag.subjects;

  Iterable<skir.ResourceOperationId> operationsAccepting(skir.ResourceId id) =>
      byOperation.entries
          .where((entry) => entry.value.destinations.contains(id))
          .map((entry) => entry.key);
}

/// Fetched once when a drag starts, so hovering is a local lookup. Retries a
/// stale observation once, as [resourceOperations] does.
@riverpod
Future<DropCandidateIndex> dropCandidates(Ref ref, ResourceDrag drag) async {
  final workspace = ref.read(realmEditingProvider(drag.scope));
  final commands = ref.watch(authoredResourceCommandsProvider(drag.scope));
  for (var attempt = 0; attempt < 2; attempt++) {
    final result = await commands.resolveDropCandidates(
      skir.ResolveDropCandidatesRequest(
        invocation: captureResourceOperationInvocation(
          document: workspace.document,
          targets: drag.subjects,
          invocationId: skir.InvocationId(value: "drop-candidates"),
        ),
        context: workspace.captureOperationContext().context,
      ),
    );
    if (!ref.mounted) throw StateError("The drag ended");
    switch (result) {
      case skir.ResolveDropCandidatesResult_resolvedWrapper(:final value):
        return DropCandidateIndex(
          drag: drag,
          byOperation: {
            for (final candidates in value) candidates.operation: candidates,
          },
        );
      case skir.ResolveDropCandidatesResult_staleObservationErrorWrapper():
        await workspace.refreshConfirmed();
      default:
        throw StateError("Drop targets are unavailable. Refresh the Realm");
    }
  }
  throw StateError("Saved resources changed again. Refresh the Realm");
}

/// One thing a drop can do. Offers at one destination sort by [rank].
@freezed
sealed class DropOffer with _$DropOffer {
  const DropOffer._();

  /// Runs a catalog operation whose drop field takes [destination].
  const factory DropOffer.operation({
    required skir.ResourceOperationDefinition operation,
    required skir.ResourceId destination,
    Offset? anchor,
  }) = OperationDropOffer;

  /// Writes a link to every dragged resource at [location].
  const factory DropOffer.link({
    required skir.ValueLocation location,
    Offset? anchor,
  }) = LinkDropOffer;

  /// Puts the dragged entry on the link of a chain at [location].
  const factory DropOffer.putOnLink({required skir.ValueLocation location}) =
      PutOnLinkDropOffer;

  /// Moves every dragged resource into the group [value] of [field].
  const factory DropOffer.regroup({
    required skir.ValuePath field,
    required String value,
  }) = RegroupDropOffer;

  String get label => switch (this) {
    OperationDropOffer(:final operation) => operation.presentation.label,
    LinkDropOffer() => "Link",
    PutOnLinkDropOffer() => "Put on this link",
    RegroupDropOffer(:final value) =>
      value.isEmpty ? "Move out of groups" : "Move to $value",
  };

  /// What the hover chip says.
  String get hint => switch (this) {
    OperationDropOffer(:final operation) =>
      operation.drop?.hint ?? operation.presentation.label,
    LinkDropOffer() => "Link here",
    PutOnLinkDropOffer() || RegroupDropOffer() => label,
  };

  String get icon => switch (this) {
    OperationDropOffer(:final operation) => operation.presentation.icon,
    LinkDropOffer() => "mdi:link-variant",
    PutOnLinkDropOffer() => "mdi:source-commit",
    RegroupDropOffer() => "mdi:folder-move-outline",
  };

  /// Menu order: group, then order, then label.
  (int, int, String) get rank => switch (this) {
    OperationDropOffer(:final operation) => (
      operationGroupRank(operation.presentation.group),
      operation.presentation.order,
      label,
    ),
    _ => (operationGroupRank(skir.OperationGroup.organize), 0, label),
  };
}

/// The display position of an operation group in menus.
int operationGroupRank(skir.OperationGroup group) => switch (group) {
  skir.OperationGroup.edit => 0,
  skir.OperationGroup.organize => 1,
  skir.OperationGroup.destructive => 2,
  _ => 3,
};

extension DropOffers on DropCandidateIndex {
  /// Offers for the most specific destination that has any, sorted by group
  /// then order.
  List<DropOffer> offersFor(
    List<DropDestination> destinations,
    AuthoringDocument document,
  ) {
    for (final destination in destinations) {
      final offers = switch (destination) {
        ResourceDestination(:final id, :final anchor) =>
          subjects.contains(id)
              ? const <DropOffer>[]
              : [
                  for (final operation in operationsAccepting(id))
                    if (document.catalog.snapshot.resourceOperations
                            .firstWhereOrNull(
                              (definition) => definition.id == operation,
                            )
                        case final definition? when definition.drop != null)
                      DropOffer.operation(
                        operation: definition,
                        destination: id,
                        anchor: anchor,
                      ),
                ],
        LinkFieldDestination() ||
        ChainLinkDestination() ||
        RegroupDestination() => drag.localOffers(destination, document),
      };
      if (offers.isNotEmpty) return offers.sortedByCompare(_rank, _compareRank);
    }
    return const [];
  }
}

/// Offers a drag can decide without its candidates.
extension LocalDropOffers on ResourceDrag {
  /// Offers for [destinations] before the drag's candidates arrive: the
  /// offers of the most specific destination that has any, or null when a
  /// resource destination before it might still offer an operation. An empty
  /// list means no destination can offer anything.
  List<DropOffer>? pendingOffersFor(
    List<DropDestination> destinations,
    AuthoringDocument document,
  ) {
    final droppable = document.catalog.snapshot.resourceOperations.any(
      (operation) => operation.drop != null,
    );
    for (final destination in destinations) {
      switch (destination) {
        case ResourceDestination(:final id):
          if (droppable && !subjects.contains(id)) return null;
        case LinkFieldDestination() ||
            ChainLinkDestination() ||
            RegroupDestination():
          final offers = localOffers(destination, document);
          if (offers.isNotEmpty) {
            return offers.sortedByCompare(_rank, _compareRank);
          }
      }
    }
    return const [];
  }

  /// The link or regroup offers at [destination], which need no round trip.
  List<DropOffer> localOffers(
    DropDestination destination,
    AuthoringDocument document,
  ) => switch (destination) {
    ResourceDestination() => const [],
    LinkFieldDestination(:final location, :final anchor) => [
      if (document.canLinkAll(location, subjects))
        DropOffer.link(location: location, anchor: anchor),
    ],
    ChainLinkDestination(:final location) => [
      if (subjects case [final entry]
          when document.leadsFrom(entry) &&
              document.whyNotOnLink(entry, location) == null)
        DropOffer.putOnLink(location: location),
    ],
    RegroupDestination(:final field, :final value) => [
      if (document.regroupedValues(this, field, value) case final values?
          when values.entries.any(
            (entry) => document.textAt(entry.key, field) != entry.value,
          ))
        DropOffer.regroup(field: field, value: value),
    ],
  };
}

(int, int, String) _rank(DropOffer offer) => offer.rank;

int _compareRank((int, int, String) left, (int, int, String) right) =>
    switch (left.$1.compareTo(right.$1)) {
      0 => switch (left.$2.compareTo(right.$2)) {
        0 => left.$3.compareTo(right.$3),
        final order => order,
      },
      final group => group,
    };

/// Link field and group facts the panel can decide locally, without a round
/// trip.
extension ResourceDropFacts on AuthoringDocument {
  /// The text at [field] of [resource], or null when it has none.
  String? textAt(skir.ResourceId resource, skir.ValuePath field) => answer(
    (#text, resource, field),
    (it) => it._textAt(resource, field),
  );

  String? _textAt(skir.ResourceId resource, skir.ValuePath field) =>
      switch (this.resource(resource)?.readAt(field)) {
        PortablePathValue(:final value) => value.authoredPayload.authoredString,
        _ => null,
      };

  /// The value [field] takes for each dragged resource in group [value], or
  /// null when a dragged resource has no such field or a dragged group would
  /// move into itself.
  Map<skir.ResourceId, String>? regroupedValues(
    ResourceDrag drag,
    skir.ValuePath field,
    String value,
  ) {
    final group = drag.group;
    if (group != null &&
        (group.field != field ||
            value == group.path ||
            value.startsWith("${group.path}."))) {
      return null;
    }
    final values = <skir.ResourceId, String>{};
    for (final subject in drag.subjects) {
      final current = textAt(subject, field);
      if (current == null &&
          resource(subject)?.readAt(field)
              is! PortablePathValue<skir.DataValue>) {
        return null;
      }
      values[subject] = switch (group) {
        null => value,
        final group => _joinPath([
          value,
          group.path.split(".").last,
          if ((current ?? "").startsWith("${group.path}."))
            (current ?? "").substring(group.path.length + 1),
        ]),
      };
    }
    return values;
  }
}

String _joinPath(List<String> segments) =>
    segments.where((segment) => segment.isNotEmpty).join(".");

/// Runs drop offers for one drag. Operation offers go through the same path
/// as menus; link and group writes are direct edits the planner validates.
extension DropOfferRuns on DropOffer {
  Future<void> run(
    WidgetRef ref,
    ResourceDrag drag, {
    required bool Function() canMutate,
  }) async {
    final workspace = ref.read(realmEditingProvider(drag.scope));
    final document = workspace.document;
    switch (this) {
      case OperationDropOffer(
        :final operation,
        :final destination,
        :final anchor,
      ):
        await ResourceSelectionOperation(
          scope: drag.scope,
          invocation: captureResourceOperationInvocation(
            document: document,
            targets: drag.subjects,
          ),
          operation: skir.ResolvedResourceOperation(
            definition: operation,
            availability: skir.OperationAvailability.enabled,
            // Nobody holds a drop. Its preview tells what it leads to.
            consequence: null,
          ),
          canMutate: canMutate,
        ).executeOn(
          ref,
          initialInput: seedDropInput(
            document,
            operation,
            destination: destination,
            anchor: anchor,
          ),
        );
      case LinkDropOffer(:final location, :final anchor):
        final item = await _startOfItem(ref, drag.scope, document, location);
        if (!canMutate()) return;
        _report(
          ref,
          workspace.edit(
            label: "Link resources",
            apply: (edit) => edit.linkDropped(
              location,
              drag.subjects,
              anchor: anchor,
              item: item,
            ),
          ),
        );
      case PutOnLinkDropOffer(:final location):
        final [entry] = drag.subjects;
        final list = document.waysFrom(entry);
        if (list == null) return;
        final item = await _startOfItem(ref, drag.scope, document, list);
        if (!canMutate()) return;
        _report(
          ref,
          workspace.edit(
            label: "Put on link",
            apply: (edit) => edit.putOnLink(location, entry, item),
          ),
        );
      case RegroupDropOffer(:final field, :final value):
        if (!canMutate()) return;
        final values = document.regroupedValues(drag, field, value);
        if (values == null) return;
        _report(
          ref,
          workspace.edit(
            label: "Move to group",
            apply: (edit) {
              for (final entry in values.entries) {
                final result = edit.setPayload(
                  skir.ValueLocation(resource: entry.key, path: field),
                  skir.DataValue.wrapStringValue(entry.value),
                );
                if (result case PortablePathUnavailable(:final message)) {
                  throw StateError(message);
                }
              }
            },
          ),
        );
    }
  }

  static Future<PreparedLinkItem?> _startOfItem(
    WidgetRef ref,
    AuthoringScope scope,
    AuthoringDocument document,
    skir.ValueLocation list,
  ) => document.startOfLinkItem(
    list,
    ref.read(authoredResourceCommandsProvider(scope)).prepareValue,
  );

  void _report(WidgetRef ref, EditStageResult result) {
    if (ref.context.mounted) result.report(ref.context);
  }
}

/// The operation input a drop starts from: the drop field holds
/// [destination], a placement anchor field holds [anchor], every other field
/// its default. The Realm prepares it before the operation runs.
skir.DataValue? seedDropInput(
  AuthoringDocument document,
  skir.ResourceOperationDefinition operation, {
  required skir.ResourceId destination,
  Offset? anchor,
}) {
  final drop = operation.drop;
  final input = document.catalog.snapshot.capabilities
      .whereType<skir.CapabilityDefinition_authoringWrapper>()
      .map((item) => item.value)
      .firstWhereOrNull((item) => item.capabilityId == operation.capability)
      ?.input;
  final actual = input == null ? null : document.catalog.namedUse(input.type);
  if (drop == null || actual == null) return null;
  final fields = document.catalog.fields(selectionOfUse(actual));
  final record = skir.DataValue.createRecord(
    fields: [
      for (final field in fields)
        skir.FieldValue(
          name: field.template.key,
          value: switch (placementAnchorOf(field.type)) {
            final type? when anchor != null => placementAnchor(type, anchor),
            _ => document.defaultValue(field.type),
          },
        ),
    ],
  );
  final target = switch (record.readAt(drop.input)) {
    PortablePathValue(:final value) => value,
    PortablePathUnavailable() => null,
  };
  if (target == null) return null;
  return switch (record.replaceAt(
    drop.input,
    target.withAuthoredPayload(
      skir.DataValue.wrapStringValue(destination.value),
    ),
  )) {
    PortablePathValue(:final value) => skir.DataValue.createNamed(
      actualType: actual,
      payload: value,
    ),
    PortablePathUnavailable() => null,
  };
}
