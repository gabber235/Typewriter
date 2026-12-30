import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "portable_link_choices.freezed.dart";

@freezed
abstract class ResolvedReference with _$ResolvedReference {
  const factory ResolvedReference({
    required skir.ConnectIntent connection,
    @Default([]) List<ReferenceMaterialization> materializations,
  }) = _ResolvedReference;
}

@freezed
sealed class ReferenceMaterialization with _$ReferenceMaterialization {
  const factory ReferenceMaterialization.value(skir.InsertIntent intent) =
      ReferenceValueInsertion;
  const factory ReferenceMaterialization.preparedItem({
    required skir.ValueLocation at,
    required skir.ItemId? after,
    required skir.ItemId item,
    required skir.ValuePreparationRequest request,
    required skir.PreparedValue prepared,
  }) = PreparedReferenceInsertion;
  const factory ReferenceMaterialization.preparedRecord({
    required skir.ValueLocation at,
    required skir.ValuePreparationRequest request,
    required skir.PreparedValue prepared,
  }) = PreparedReferenceRecord;
}

@freezed
sealed class ReferenceChoice with _$ReferenceChoice {
  const factory ReferenceChoice.existing(ResolvedReference reference) =
      ExistingReference;
  const factory ReferenceChoice.createResource(
    ResourceCreationTemplate template,
  ) = NewResourceReference;
  const factory ReferenceChoice.createCounterpart(
    PortableNewCounterpartChoice slot,
  ) = NewEmbeddedCounterpart;
}

/// Stages membership changes against the observed target sequence. Retained
/// occurrences keep their IDs and order; this does not reorder them to match
/// [proposed]. New targets must have an unambiguous automatic counterpart.
/// A caller must stage this inside its edit preparation boundary so a later
/// failure does not publish a partially assembled operation group.
void replacePortableLinkCollection({
  required PortableAuthoringEdit draft,
  required CheckedEditorCatalog catalog,
  required skir.ResourceId resource,
  required String field,
  required List<skir.ResourceId> expected,
  required List<skir.ResourceId> proposed,
}) {
  final containing = skir.ValuePath(
    segments: [skir.PathSegment.createField(name: field)],
  );
  final record = draft.resource(resource);
  final items = record?.authoredField(field)?.authoredItems?.toList();
  if (record == null || items == null) {
    throw StateError("The $field link collection is unavailable");
  }
  final current = [
    for (final item in items)
      if (item.value.authoredLink case final link?) link.target.resource,
  ];
  if (!_sameResources(current, expected)) {
    throw StateError("The $field link collection changed");
  }
  final remaining = List<skir.ResourceId>.of(proposed);
  for (final item in items) {
    final link = item.value.authoredLink;
    if (link == null) continue;
    final retained = remaining.indexOf(link.target.resource);
    if (retained >= 0) {
      remaining.removeAt(retained);
      continue;
    }
    draft.disconnect(
      skir.LinkOccurrence(
        id: skir.LinkOccurrenceId(
          endpoint: link.endpoint,
          location: skir.ValueLocation(
            resource: resource,
            path: skir.ValuePath(
              segments: [
                ...containing.segments,
                skir.PathSegment.createItem(id: item.id),
              ],
            ),
          ),
        ),
        source: resource,
        target: link.target,
      ),
    );
  }
  var index = 0;
  for (final target in remaining) {
    late skir.ItemId item;
    late skir.ValueLocation source;
    do {
      item = skir.ItemId(value: "panel:link:${draft.operationCount}:$index");
      index++;
      source = skir.ValueLocation(
        resource: resource,
        path: skir.ValuePath(
          segments: [
            ...containing.segments,
            skir.PathSegment.createItem(id: item),
          ],
        ),
      );
    } while (record.readAt(source.path) is PortablePathValue<skir.DataValue>);
    final plans = draft.linkPlans(catalog: catalog, source: source);
    final choices = switch (plans) {
      PortableLinkPlanReady(:final plans) => [
        for (final plan in plans)
          for (final choice in plan.targets)
            if (choice.resource == target && choice.automaticCounterpart) plan,
      ],
      PortableLinkPlanUnavailable() => const <PortableLinkPlan>[],
    };
    if (choices.length != 1) {
      throw StateError("The $field link target requires an explicit choice");
    }
    final plan = choices.single;
    final choice = plan.targets.singleWhere(
      (choice) => choice.resource == target,
    );
    draft.applyResolvedReference(
      draft.resolveReference(catalog: catalog, plan: plan, target: choice),
    );
  }
}

bool _sameResources(List<skir.ResourceId> first, List<skir.ResourceId> second) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    if (first[index] != second[index]) return false;
  }
  return true;
}

/// Plans links from this view and the catalog relation contract. Plans are
/// observations of the current draft, so callers must resolve them again within
/// edit preparation after any asynchronous counterpart creation.
extension ReferencePlanning on PortableAuthoringView {
  /// Each plan covers [among] in that order, or every resource when null.
  PortableLinkPlanResult linkPlans({
    required CheckedEditorCatalog catalog,
    required skir.ValueLocation source,
    Iterable<skir.ResourceId>? among,
  }) {
    final sourceRecord = resource(source.resource);
    if (sourceRecord == null) {
      return const PortableLinkPlanUnavailable("The source resource is absent");
    }
    final current = switch (sourceRecord.readAt(source.path)) {
      PortablePathValue(value: final value) => value.authoredLink,
      PortablePathUnavailable() => null,
    };
    final reference = catalog.referenceTypeAt(sourceRecord, source.path);
    if (reference == null ||
        current != null && current.endpoint != reference.endpoint) {
      return const PortableLinkPlanUnavailable(
        "The link endpoint is unavailable at this location",
      );
    }
    final relation = catalog.snapshot.relations
        .where(
          (candidate) =>
              candidate.first.id == reference.endpoint ||
              candidate.second.id == reference.endpoint,
        )
        .singleOrNull;
    if (relation == null) {
      return const PortableLinkPlanUnavailable(
        "The link relation is unavailable",
      );
    }
    final sourceEndpoint = relation.first.id == reference.endpoint
        ? relation.first
        : relation.second;
    final sourceMatch = catalog.applyMatch(
      sourceEndpoint.resource,
      sourceRecord.configuration,
    );
    if (sourceMatch == null ||
        catalog.fits(sourceRecord.configuration, sourceMatch) !=
            ResourceFit.yes) {
      return const PortableLinkPlanUnavailable(
        "The relation endpoint does not accept this resource type",
      );
    }
    final opposite = relation.first.id == reference.endpoint
        ? relation.second
        : relation.first;
    final sourceOccurrence = skir.LinkOccurrence(
      id: skir.LinkOccurrenceId(endpoint: reference.endpoint, location: source),
      source: source.resource,
      target:
          current?.target ??
          skir.LinkTarget(
            resource: skir.ResourceId.defaultInstance,
            opposite: null,
            inlet: null,
          ),
    );
    // A page does not name the use of a book among what it holds. Where one can
    // stand follows from the inlets and outlets of its book.
    final standing = relation.ownsResources && isUse(source.resource, catalog);
    bool accepted(skir.ResourceMatch target) =>
        standing ||
        catalog.fits(sourceRecord.configuration, target) == ResourceFit.yes;
    final targets = <PortableLinkTargetChoice>[];
    for (final id in among ?? resources.keys) {
      final record = resource(id);
      if (record == null) continue;
      if (relation.linksResources) {
        targets.addAll(_pointChoices(id, reference.target, catalog));
      }
      if (catalog.fits(record.configuration, reference.target) !=
              ResourceFit.yes &&
          !(relation.ownsResources && isUse(id, catalog))) {
        continue;
      }
      final oppositeBindings = catalog
          .endpointBindings(record.configuration)
          .where((candidate) => candidate.template.endpoint == opposite.id)
          .toList(growable: false);
      final compatibleBindings = oppositeBindings
          .where(
            (candidate) => switch (candidate.target) {
              final target? when candidate.isAvailable => accepted(target),
              _ => false,
            },
          )
          .toList(growable: false);
      final direct =
          compatibleBindings.length == 1 &&
          catalog
              .nominalDefinitions(record.configuration)
              .contains(compatibleBindings.single.template.valueOwner);
      final existing = <skir.LinkOccurrence>[];
      final creatable = <PortableNewCounterpartChoice>[];
      final locations = catalog
          .referenceLocations(record)
          .where((location) => location.endpoint == opposite.id)
          .toList();
      final collections = catalog
          .referenceCollections(record)
          .where((location) => location.endpoint == opposite.id)
          .toList();
      final compatibleLocations = locations.where(
        (location) => accepted(location.target),
      );
      final compatibleCollections = collections.where(
        (location) => accepted(location.target),
      );
      for (final location in compatibleLocations) {
        final previous = switch (record.readAt(location.path)) {
          PortablePathValue(value: final value) => value.authoredLink?.target,
          PortablePathUnavailable() => null,
        };
        existing.add(
          skir.LinkOccurrence(
            id: skir.LinkOccurrenceId(
              endpoint: opposite.id,
              location: skir.ValueLocation(resource: id, path: location.path),
            ),
            source: id,
            target:
                previous ??
                skir.LinkTarget(
                  resource: source.resource,
                  opposite: source.path,
                  inlet: null,
                ),
          ),
        );
      }
      for (final oppositeBinding in compatibleBindings) {
        if (!direct) {
          creatable.addAll(
            _newCounterpartChoices(
              catalog: catalog,
              resource: id,
              record: record,
              binding: oppositeBinding,
            ),
          );
        }
      }
      final unfinishedForms = catalog
          .unselectedReferenceForms(record, opposite.id)
          .toList();
      targets.add(
        PortableLinkTargetChoice(
          resource: id,
          automaticCounterpart:
              (oppositeBindings.isEmpty &&
                  locations.isEmpty &&
                  collections.isEmpty &&
                  unfinishedForms.isEmpty) ||
              direct,
          collections: [
            for (final location in compatibleCollections)
              skir.ValueLocation(resource: id, path: location.path),
          ],
          disabledReason:
              unfinishedForms.isNotEmpty &&
                  existing.isEmpty &&
                  compatibleCollections.isEmpty &&
                  creatable.isEmpty
              ? "Select a form at ${unfinishedForms.first.segments.map((segment) => segment is skir.PathSegment_fieldWrapper ? segment.value.name : "item").join(" / ")} to expose its counterpart"
              : (oppositeBindings.isNotEmpty ||
                        locations.isNotEmpty ||
                        collections.isNotEmpty) &&
                    compatibleBindings.isEmpty &&
                    compatibleLocations.isEmpty &&
                    compatibleCollections.isEmpty
              ? (oppositeBindings.any((binding) => !binding.isAvailable)
                    ? "The opposite endpoint type is unavailable"
                    : "The opposite endpoint does not accept this resource type")
              : null,
          existing: List.unmodifiable(existing),
          creatable: List.unmodifiable(_distinctNewChoices(creatable)),
        ),
      );
    }
    return PortableLinkPlanReady([
      PortableLinkPlan(
        source: sourceOccurrence,
        relation: relation,
        opposite: opposite,
        targetMatch: reference.target,
        targets: List.unmodifiable(targets),
      ),
    ]);
  }

  /// The inlets of the use [id] that lead to something [target] accepts, or the
  /// outlet [id] itself, since what is behind one differs per use.
  Iterable<PortableLinkTargetChoice> _pointChoices(
    skir.ResourceId id,
    skir.ResourceMatch target,
    CheckedEditorCatalog catalog,
  ) sync* {
    PortableLinkTargetChoice choice({skir.ResourceId? inlet}) =>
        PortableLinkTargetChoice(
          resource: id,
          inlet: inlet,
          automaticCounterpart: true,
          existing: const [],
          creatable: const [],
        );
    if (isOutlet(id, catalog)) yield choice();
    if (!isUse(id, catalog)) return;
    for (final inlet in inletsOf(id, catalog)) {
      final end = behindInlet(inlet, catalog);
      final record = end == null ? null : resource(end);
      if (record != null &&
          catalog.fits(record.configuration, target) == ResourceFit.yes) {
        yield choice(inlet: inlet);
      }
    }
  }

  /// Resolves an automatic or explicitly selected inverse to stable locations.
  /// Returns the materializations needed before connecting, without editing the
  /// view. Ambiguous or occupied implicit counterparts require an explicit choice.
  ResolvedReference resolveReference({
    required CheckedEditorCatalog catalog,
    required PortableLinkPlan plan,
    required PortableLinkTargetChoice target,
    skir.CounterpartChoice? counterpart,
    skir.ValueLocation? collection,
  }) {
    if (target.disabledReason case final reason?) throw StateError(reason);
    final materializations = <ReferenceMaterialization>[];
    var resolved = counterpart;
    if (resolved case skir.CounterpartChoice_newWrapper(:final value)) {
      final targetRecord = resource(target.resource);
      final sourceRecord = resource(plan.source.source);
      if (targetRecord == null ||
          sourceRecord == null ||
          value.containing.resource != target.resource) {
        throw StateError("The counterpart resources are unavailable");
      }
      final prepared = value.prepared;
      final selection = prepared.recordContent.configuration;
      final request = skir.ValuePreparationRequest(
        catalog: generation,
        target: skir.PreparationTarget.wrapRecord(selection),
        suppliedValue: skir.DataValue.createRecord(fields: const []),
      );
      var embedded = value.containing;
      final current = switch (read(value.containing)) {
        PortablePathValue(value: final value) => value,
        PortablePathUnavailable() => null,
      };
      final items = current?.authoredItems?.toList();
      if (items != null) {
        final item = skir.ItemId(value: "panel:reference:${const Uuid().v4()}");
        materializations.add(
          ReferenceMaterialization.preparedItem(
            at: value.containing,
            after: items.lastOrNull?.id,
            item: item,
            request: request,
            prepared: prepared,
          ),
        );
        embedded = skir.ValueLocation(
          resource: target.resource,
          path: skir.ValuePath(
            segments: [
              ...value.containing.path.segments,
              skir.PathSegment.createItem(id: item),
            ],
          ),
        );
      } else {
        materializations.add(
          ReferenceMaterialization.preparedRecord(
            at: value.containing,
            request: request,
            prepared: prepared,
          ),
        );
      }
      final paths = <skir.ValuePath>{
        for (final reference in catalog.referenceLocations(
          prepared.recordContent,
        ))
          if (reference.endpoint == plan.opposite.id &&
              catalog.fits(sourceRecord.configuration, reference.target) ==
                  ResourceFit.yes)
            skir.ValuePath(
              segments: [...embedded.path.segments, ...reference.path.segments],
            ),
      };
      if (paths.length != 1) {
        throw StateError(
          "The prepared counterpart requires an exact link location",
        );
      }
      resolved = skir.CounterpartChoice.wrapExisting(
        skir.LinkOccurrence(
          id: skir.LinkOccurrenceId(
            endpoint: plan.opposite.id,
            location: skir.ValueLocation(
              resource: target.resource,
              path: paths.single,
            ),
          ),
          source: target.resource,
          target: skir.LinkTarget(
            resource: plan.source.source,
            opposite: plan.source.id.location.path,
            inlet: null,
          ),
        ),
      );
    }
    if (resolved == null) {
      final record = resource(target.resource);
      if (record == null) {
        throw StateError("The counterpart resource is unavailable");
      }
      final selectedCollection =
          collection ??
          (target.automaticCounterpart && target.collections.length == 1
              ? target.collections.single
              : null);
      if (selectedCollection != null) {
        if (!target.collections.contains(selectedCollection)) {
          throw StateError("The counterpart collection is unavailable");
        }
        final matches = target.existing
            .where(
              (occurrence) =>
                  occurrence.id.location.path.segments.length ==
                      selectedCollection.path.segments.length + 1 &&
                  skir.ValuePath(
                        segments: occurrence.id.location.path.segments.take(
                          selectedCollection.path.segments.length,
                        ),
                      ) ==
                      selectedCollection.path &&
                  occurrence.target.resource == plan.source.source &&
                  occurrence.target.opposite == plan.source.id.location.path,
            )
            .toList(growable: false);
        if (matches.length > 1) {
          throw StateError("Choose the exact existing counterpart occurrence");
        }
        if (matches.length == 1) {
          resolved = skir.CounterpartChoice.wrapExisting(matches.single);
        } else {
          final items = switch (read(selectedCollection)) {
            PortablePathValue(value: final value) =>
              value.authoredItems?.toList() ??
                  (value.authoredPayload == skir.DataValue.unfilled
                      ? <skir.ListItem>[]
                      : null),
            PortablePathUnavailable() => null,
          };
          if (items == null) {
            throw StateError("The counterpart collection is unavailable");
          }
          final item = skir.ItemId(
            value: "panel:reference:${const Uuid().v4()}",
          );
          materializations.add(
            ReferenceMaterialization.value(
              skir.InsertIntent(
                at: selectedCollection,
                after: items.lastOrNull?.id,
                item: skir.ListItem(id: item, value: skir.DataValue.unfilled),
              ),
            ),
          );
          resolved = skir.CounterpartChoice.wrapExisting(
            skir.LinkOccurrence(
              id: skir.LinkOccurrenceId(
                endpoint: plan.opposite.id,
                location: skir.ValueLocation(
                  resource: target.resource,
                  path: skir.ValuePath(
                    segments: [
                      ...selectedCollection.path.segments,
                      skir.PathSegment.createItem(id: item),
                    ],
                  ),
                ),
              ),
              source: target.resource,
              target: skir.LinkTarget(
                resource: plan.source.source,
                opposite: plan.source.id.location.path,
                inlet: null,
              ),
            ),
          );
        }
      } else if (target.automaticCounterpart && target.existing.length == 1) {
        final candidate = target.existing.single;
        final previous = switch (read(candidate.id.location)) {
          PortablePathValue(value: final value) => value.authoredLink?.target,
          PortablePathUnavailable() => null,
        };
        if (previous != null &&
            (previous.resource != plan.source.source ||
                previous.opposite != null &&
                    previous.opposite != plan.source.id.location.path)) {
          throw StateError(
            "The counterpart is already linked. Choose its location explicitly",
          );
        }
        resolved = skir.CounterpartChoice.wrapExisting(candidate);
      } else if (!target.automaticCounterpart ||
          target.existing.isNotEmpty ||
          target.collections.isNotEmpty) {
        throw StateError("Choose the counterpart location explicitly");
      }
    }
    return ResolvedReference(
      connection: skir.ConnectIntent(
        source: plan.source,
        target: target.resource,
        counterpart: resolved,
        inlet: target.inlet,
      ),
      materializations: materializations,
    );
  }
}

Iterable<PortableNewCounterpartChoice> _newCounterpartChoices({
  required CheckedEditorCatalog catalog,
  required skir.ResourceId resource,
  required skir.AuthoringRecord record,
  required AppliedEndpointBinding binding,
}) sync* {
  final segments = binding.template.relativePath.segments.toList(
    growable: false,
  );

  Iterable<PortableNewCounterpartChoice> visit(
    skir.ValuePath path,
    skir.TypeSelection selection,
    int index,
  ) sync* {
    if (index >= segments.length) return;
    final segment = segments[index];
    switch (segment) {
      case skir.FieldPatternSegment_fieldWrapper(:final value):
        final field = catalog
            .fields(selection)
            .where((candidate) => candidate.template.key == value.name)
            .firstOrNull;
        if (field == null || field.type == null) return;
        if (field.template.owner.definition == binding.template.valueOwner &&
            path.segments.isNotEmpty) {
          final current = record.readAt(path);
          final empty = switch (current) {
            PortablePathValue(value: final value) =>
              value == skir.DataValue.unfilled || value == skir.DataValue.null_,
            PortablePathUnavailable() => true,
          };
          if (empty) {
            if (catalog.selected(selection)?.definition.id ==
                binding.template.valueOwner) {
              yield PortableNewCounterpartChoice(
                containing: skir.ValueLocation(resource: resource, path: path),
                selection: selection,
              );
            }
          }
        }
        final next = skir.ValuePath(
          segments: [
            ...path.segments,
            skir.PathSegment.createField(name: value.name),
          ],
        );
        final named = catalog.namedUse(field.type);
        if (named == null) return;
        yield* visit(next, selectionOfUse(named), index + 1);
      case final value when value == skir.FieldPatternSegment.items:
        final collectionType = path.segments.isEmpty
            ? null
            : catalog.valueTypeAt(record.configuration, path);
        final itemType = catalog.collectionItemType(collectionType);
        final named = catalog.namedUse(itemType);
        if (named == null) return;
        if (named.definition == binding.template.valueOwner) {
          yield PortableNewCounterpartChoice(
            containing: skir.ValueLocation(resource: resource, path: path),
            selection: selectionOfUse(named),
          );
        }
        final items = switch (record.readAt(path)) {
          PortablePathValue(value: final value) => value.authoredItems,
          PortablePathUnavailable() => null,
        };
        for (final item in items ?? const <skir.ListItem>[]) {
          yield* visit(
            skir.ValuePath(
              segments: [
                ...path.segments,
                skir.PathSegment.createItem(id: item.id),
              ],
            ),
            selectionOfUse(named),
            index + 1,
          );
        }
      default:
    }
  }

  yield* visit(skir.ValuePath(segments: const []), record.configuration, 0);
}

Iterable<PortableNewCounterpartChoice> _distinctNewChoices(
  Iterable<PortableNewCounterpartChoice> choices,
) sync* {
  final seen = <skir.ValueLocation>{};
  for (final choice in choices) {
    if (seen.add(choice.containing)) yield choice;
  }
}

extension ResolvedReferenceEditing on PortableAuthoringEdit {
  void applyReferenceMaterialization(ReferenceMaterialization materialization) {
    final result = switch (materialization) {
      ReferenceValueInsertion(:final intent) => insert(
        intent.at,
        intent.after,
        intent.item,
      ),
      PreparedReferenceInsertion(
        :final at,
        :final after,
        :final item,
        :final request,
        :final prepared,
      ) =>
        insertPrepared(at, after, item, request, prepared),
      PreparedReferenceRecord(:final at, :final request, :final prepared) =>
        applyPreparedRecord(at, request, prepared),
    };
    if (result case PortablePathUnavailable(:final message)) {
      throw EditPreparationFailure(message);
    }
  }

  void applyResolvedReference(ResolvedReference reference) {
    for (final materialization in reference.materializations) {
      applyReferenceMaterialization(materialization);
    }
    final connection = reference.connection;
    connect(
      connection.source,
      connection.target,
      counterpart: connection.counterpart,
      inlet: connection.inlet,
    );
  }
}

/// Resolves the counterpart request shared by field and resource link commands.
Future<skir.CounterpartChoice?> preparePortableLinkCounterpart({
  required skir.CatalogGeneration generation,
  required PortableLinkCounterpartRequest counterpart,
  required Future<skir.PreparedValue> Function(skir.ValuePreparationRequest)?
  prepareValue,
}) async => switch (counterpart) {
  PortableExistingCounterpart(:final occurrence) =>
    skir.CounterpartChoice.wrapExisting(occurrence),
  PortableCreatedCounterpart(:final slot) => skir.CounterpartChoice.createNew(
    containing: slot.containing,
    prepared:
        await (prepareValue ??
            (throw StateError("Creation preparation is unavailable")))(
          skir.ValuePreparationRequest(
            catalog: generation,
            target: skir.PreparationTarget.wrapRecord(slot.selection),
            suppliedValue: skir.DataValue.createRecord(fields: const []),
          ),
        ),
  ),
  _ => null,
};
