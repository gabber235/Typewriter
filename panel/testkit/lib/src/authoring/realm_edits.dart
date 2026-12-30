import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";
import "package:typewriter_testkit/src/doubles/realm.dart";

/// Where the resources of a document can go, planned as the panel plans links.
extension RealmDestinations on AuthoringDocument {
  /// The owners all of [subjects] can move to: none that holds one already.
  Set<skir.ResourceId> newOwnersOf(Iterable<skir.ResourceId> subjects) =>
      _common(withLoad(subjects), (subject) {
        final owner = _ownerField(subject);
        if (owner == null) return const {};
        return {
          for (final target in _targets(owner))
            if (target != subject &&
                target != relations.ownerOf(subject) &&
                !relations.ownerPath(target).owners.contains(subject))
              target,
        };
      });

  /// The resources that can be linked with all of [subjects], whichever side
  /// holds the link, and are not linked with all of them yet.
  Set<skir.ResourceId> newLinksOf(Iterable<skir.ResourceId> subjects) =>
      _common(subjects, _linkable).difference(_common(subjects, _linked));

  /// The resources linked with any of [subjects].
  Set<skir.ResourceId> linkedWith(Iterable<skir.ResourceId> subjects) => {
    for (final subject in subjects) ..._linked(subject),
  };

  Set<skir.ResourceId> _common(
    Iterable<skir.ResourceId> subjects,
    Set<skir.ResourceId> Function(skir.ResourceId subject) of,
  ) => subjects.isEmpty
      ? const {}
      : subjects.map(of).reduce((left, right) => left.intersection(right));

  Set<skir.ResourceId> _linked(skir.ResourceId subject) => {
    for (final link in links)
      if (_linking.containsKey(link.contract))
        if (link.first == subject)
          link.second
        else if (link.second == subject)
          link.first,
  };

  /// Every resource that [_holderOf] finds a field for, asked at once since a
  /// page holds hundreds.
  Set<skir.ResourceId> _linkable(skir.ResourceId subject) {
    final linkable = <skir.ResourceId>{};
    final foreign = <skir.EndpointId, skir.RelationContract>{};
    for (final relation in _linking.values) {
      final own = _linkFields(subject, relation);
      if (own.isEmpty) {
        foreign[relation.first.id] = relation;
      } else if (own.length == 1) {
        linkable.addAll(
          _targets(own.single)
              .where((target) => !_closesCircle(own.single, relation, target)),
        );
      }
    }
    for (final MapEntry(key: other, value: record) in resources.entries) {
      if (linkable.contains(other)) continue;
      final fields = catalog
          .referenceCollections(record)
          .where((field) => foreign.containsKey(field.endpoint))
          .groupListsBy((field) => field.endpoint);
      for (final MapEntry(key: endpoint, value: same) in fields.entries) {
        if (same.length != 1) continue;
        final field = skir.ValueLocation(
          resource: other,
          path: same.single.path,
        );
        if (_takes(field, foreign[endpoint]!, subject)) {
          linkable.add(other);
          break;
        }
      }
    }
    return linkable..remove(subject);
  }

  /// The field that would hold a link between [subject] and [other], and the
  /// resource it would name: one of the subject, else one of the other when the
  /// subject has none for that relation.
  (skir.ValueLocation, skir.ResourceId)? _holderOf(
    skir.ResourceId subject,
    skir.ResourceId other,
  ) {
    for (final relation in _linking.values) {
      final own = _linkFields(subject, relation);
      final (fields, linked) = own.isEmpty
          ? (_linkFields(other, relation), subject)
          : (own, other);
      // Nothing says which of two fields is meant, such as what follows an
      // action and what follows it otherwise.
      if (fields.length != 1) continue;
      if (_takes(fields.single, relation, linked)) {
        return (fields.single, linked);
      }
    }
    return null;
  }

  /// The relations someone links resources with: all but ownership, the places
  /// where content names a resource, and what books say they import.
  Map<skir.RelationId, skir.RelationContract> get _linking => {
    for (final relation in catalog.snapshot.relations)
      if (!relation.ownsResources &&
          relation.id != _contentReferences &&
          !relation.families.contains(_importRules))
        relation.id: relation,
  };

  /// `ContentReferences` in Kotlin, which the Realm sets apart by this id too.
  static final _contentReferences = skir.RelationId(
    value: "4e4373d69e5a4445870fd0f8f472b2b0",
  );

  /// `ImportRule` in Kotlin.
  static final _importRules = skir.RelationFamilyId(value: "library.imports");

  /// `WITHIN_BOOK` in Kotlin: what a book fills in, shows, and lets its inlets
  /// and outlets do. Both ends of these are in that book.
  static final _withinBook = {
    for (final id in const [
      "94a7d0c3e61f42b58d3b5f17a0e9c286",
      "d3f06b1e85a9471c960e7c2d4fb8a573",
      "1c5e9f8207db46a3b2e870d4c36f5a19",
      "b81d27f64ec0493fa95c60e3d7a1f248",
    ])
      skir.RelationId(value: id),
  };

  /// The field of [resource] that names its owner.
  skir.ValueLocation? _ownerField(skir.ResourceId resource) {
    final members = {
      for (final ownership in catalog.ownershipRelations) ownership.member.id,
    };
    return catalog
        .referenceLocations(this.resource(resource)!)
        .where((field) => members.contains(field.endpoint))
        .map(
          (field) => skir.ValueLocation(resource: resource, path: field.path),
        )
        .firstOrNull;
  }

  /// The collections of [resource] that hold its links of [relation].
  List<skir.ValueLocation> _linkFields(
    skir.ResourceId resource,
    skir.RelationContract relation,
  ) => [
    for (final field in catalog.referenceCollections(this.resource(resource)!))
      if (field.endpoint == relation.first.id)
        skir.ValueLocation(resource: resource, path: field.path),
  ];

  /// Whether the collection at [field] takes [target] without closing a circle,
  /// such as a tag that would become its own parent.
  bool _takes(
    skir.ValueLocation field,
    skir.RelationContract relation,
    skir.ResourceId target,
  ) =>
      _targets(field, [target]).isNotEmpty &&
      !_closesCircle(field, relation, target);

  bool _closesCircle(
    skir.ValueLocation field,
    skir.RelationContract relation,
    skir.ResourceId target,
  ) {
    if (!relation.families.contains(skir.acyclicRelationFamily)) return false;
    final reached = <skir.ResourceId>{};
    final pending = [target];
    while (pending.isNotEmpty) {
      final current = pending.removeLast();
      if (!reached.add(current)) continue;
      pending.addAll([
        for (final link in links)
          if (link.contract == relation.id && link.first == current)
            link.second,
      ]);
    }
    return reached.contains(field.resource);
  }

  /// What the reference at [field], or a new item of the collection there, can
  /// link without asking which counterpart it takes.
  Set<skir.ResourceId> _targets(
    skir.ValueLocation field, [
    Iterable<skir.ResourceId>? among,
  ]) => switch (linkPlans(
    catalog: catalog,
    source:
        linkItemsAt(field)?.linkIn(field, skir.ItemId(value: "new")) ?? field,
    among: among,
  )) {
    PortableLinkPlanReady(:final plans) => {
      for (final plan in plans)
        for (final target in plan.targets)
          if (target.automaticCounterpart &&
              target.disabledReason == null &&
              // A drop links with the thing itself, never through a point.
              target.inlet == null &&
              !isOutlet(target.resource, catalog))
            if (!_withinBook.contains(plan.relation.id) ||
                bookOf(target.resource, catalog) ==
                    bookOf(field.resource, catalog))
              target.resource,
    },
    PortableLinkPlanUnavailable() => const {},
  };
}

/// What the operations every Realm offers do to a document. Where the Realm
/// asks which of several fields holds a link, these take the first.
extension RealmEdits on AuthoringEdit {
  /// Lets [resource] lead to [target] through [outlet], with a link that starts
  /// as the Realm double starts one.
  void linkThrough(
    skir.ResourceId resource,
    LinkOutletField outlet,
    skir.ResourceId target,
  ) {
    final document = toDocument();
    final record = outlet.items?.record;
    final request = record == null
        ? null
        : skir.ValuePreparationRequest(
            catalog: document.generation,
            target: skir.PreparationTarget.wrapRecord(record),
            suppliedValue: skir.DataValue.createRecord(fields: const []),
          );
    linkDropped(
      outlet.of(resource),
      [target],
      item: request == null
          ? null
          : PreparedLinkItem(
              request: request,
              prepared: document.prepareValue(request),
            ),
    );
  }

  /// Moves [subjects] to [destination], where graph members come to stand around
  /// [anchor], else in the free place nearest the one they had.
  void moveTo(
    List<skir.ResourceId> subjects,
    skir.ResourceId destination, {
    Offset? anchor,
  }) {
    final document = toDocument();
    final occupants = document.relations.ownedBy(destination);
    final moved = document.withLoad(subjects);
    for (final subject in moved) {
      linkDropped(toDocument()._ownerField(subject)!, [destination]);
    }
    _place(moved, occupants, anchor);
  }

  /// Links each of [subjects] with [target], in a field of the subject when one
  /// can hold it.
  void linkWith(List<skir.ResourceId> subjects, skir.ResourceId target) {
    for (final subject in subjects) {
      final document = toDocument();
      if (document._linked(subject).contains(target)) continue;
      final (field, linked) = document._holderOf(subject, target)!;
      linkDropped(field, [linked]);
    }
  }

  /// Removes the links between [subjects] and [target], whichever side holds
  /// them.
  void unlinkFrom(List<skir.ResourceId> subjects, skir.ResourceId target) {
    final document = toDocument();
    for (final link in document.links) {
      if (!document._linking.containsKey(link.contract)) continue;
      if (!(subjects.contains(link.first) && link.second == target ||
          subjects.contains(link.second) && link.first == target)) {
        continue;
      }
      disconnect(_occurrenceOf(link));
    }
  }

  /// Copies [subjects] with everything they own below their owners, and returns
  /// the copies. Links inside a copy point at the copies.
  List<skir.ResourceId> duplicate(List<skir.ResourceId> subjects) {
    final document = toDocument();
    final copies = <skir.ResourceId, skir.ResourceId>{};
    final pending = [...subjects];
    while (pending.isNotEmpty) {
      final original = pending.removeLast();
      if (copies.containsKey(original)) continue;
      copies[original] = skir.ResourceId(value: const Uuid().v4());
      pending.addAll(document.relations.ownedBy(original));
    }
    for (final MapEntry(key: original, value: copy) in copies.entries) {
      create(copy, resource(original)!._withoutLinks);
    }
    final relations = {
      for (final relation in document.catalog.snapshot.relations)
        relation.id: relation,
    };
    for (final link in document.links) {
      final held = _occurrenceOf(link);
      final holder = copies[held.source];
      if (holder == null) continue;
      final other = held.target.resource;
      final kept =
          copies.containsKey(other) ||
          relations[link.contract]!.ownsResources ||
          held.id.endpoint == relations[link.contract]!.first.id;
      if (!kept) continue;
      final target = copies[other] ?? other;
      final opposite = copies.containsKey(other) ? held.target.opposite : null;
      connect(
        skir.LinkOccurrence(
          id: skir.LinkOccurrenceId(
            endpoint: held.id.endpoint,
            location: skir.ValueLocation(
              resource: holder,
              path: held.id.location.path,
            ),
          ),
          source: holder,
          target: skir.LinkTarget(
            resource: target,
            opposite: opposite,
            inlet: null,
          ),
        ),
        target,
      );
    }
    for (final subject in subjects) {
      final owner = document.relations.ownerOf(subject);
      final copy = copies[subject]!;
      // The loop above misses an ownership that the owner outside stores.
      if (owner == null || toDocument().relations.ownerOf(copy) != null) {
        continue;
      }
      linkDropped(toDocument()._ownerField(copy)!, [owner]);
    }
    final roots = [for (final subject in subjects) copies[subject]!];
    for (final MapEntry(key: owner, value: placed)
        in roots.groupListsBy(toDocument().relations.ownerOf).entries) {
      if (owner == null) continue;
      _place(
        placed,
        toDocument().relations
            .ownedBy(owner)
            .where((it) => !placed.contains(it)),
        null,
      );
    }
    return roots;
  }

  void _place(
    List<skir.ResourceId> subjects,
    Iterable<skir.ResourceId> occupants,
    Offset? anchor,
  ) {
    final bounds = [
      for (final subject in subjects) ?resource(subject)?.graphRect(catalog!),
    ].graphBounds;
    if (bounds == null) return;
    placeGraphMembers(
      subjects,
      occupants,
      anchor ?? bounds.center,
      exact: anchor != null,
    );
  }

  /// [link] as the end that stores it, the first when both do.
  skir.LinkOccurrence _occurrenceOf(skir.LinkProjection link) {
    final contract = catalog!.snapshot.relations.firstWhere(
      (relation) => relation.id == link.contract,
    );
    skir.LinkOccurrence held(
      skir.EndpointId endpoint,
      skir.ResourceId source,
      skir.ValuePath at,
      skir.ResourceId target,
      skir.ValuePath? opposite,
    ) => skir.LinkOccurrence(
      id: skir.LinkOccurrenceId(
        endpoint: endpoint,
        location: skir.ValueLocation(resource: source, path: at),
      ),
      source: source,
      target: skir.LinkTarget(
        resource: target,
        opposite: opposite,
        inlet: null,
      ),
    );
    return switch ((link.firstLocation, link.secondLocation)) {
      (final first?, final second) => held(
        contract.first.id,
        link.first,
        first,
        link.second,
        second,
      ),
      (null, final second?) => held(
        contract.second.id,
        link.second,
        second,
        link.first,
        null,
      ),
      _ => throw StateError("Neither end stores the link ${link.contract}"),
    };
  }
}

extension on skir.AuthoringRecord {
  /// This record with every place that held a link empty, and without the items
  /// that were one.
  skir.AuthoringRecord get _withoutLinks => skir.AuthoringRecord(
    types: types,
    configuration: configuration,
    fields: [
      for (final field in fields)
        skir.FieldValue(name: field.name, value: _unlinked(field.value)),
    ],
  );

  static skir.DataValue _unlinked(skir.DataValue value) {
    List<skir.ListItem> items(Iterable<skir.ListItem> items) => [
      for (final item in items)
        if (item.value.authoredLink == null)
          skir.ListItem(id: item.id, value: _unlinked(item.value)),
    ];
    return switch (value) {
      _ when value.authoredLink != null => skir.DataValue.unfilled,
      skir.DataValue_namedWrapper(:final value) => skir.DataValue.createNamed(
        actualType: value.actualType,
        payload: _unlinked(value.payload),
      ),
      skir.DataValue_recordWrapper(:final value) => skir.DataValue.createRecord(
        fields: [
          for (final field in value.fields)
            skir.FieldValue(name: field.name, value: _unlinked(field.value)),
        ],
      ),
      skir.DataValue_listValueWrapper(:final value) =>
        skir.DataValue.createListValue(items: items(value.items)),
      skir.DataValue_setValueWrapper(:final value) =>
        skir.DataValue.createSetValue(items: items(value.items)),
      _ => value,
    };
  }
}
