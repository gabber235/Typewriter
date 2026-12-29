import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "authored_graph_linking.freezed.dart";

/// A field of a resource from which links leave: a link, a collection of
/// links, or a collection whose items each hold one link in [within].
@freezed
abstract class LinkOutletField with _$LinkOutletField {
  const factory LinkOutletField({
    required String name,
    required skir.ResourceMatch target,

    /// The type of the items of a collection of records.
    skir.TypeUse? item,
    String? within,
    @Default(false) bool collection,
  }) = _LinkOutletField;

  const LinkOutletField._();

  skir.ValuePath get path => editorRootPath.field(name);

  /// Where it is on [resource].
  skir.ValueLocation of(skir.ResourceId resource) =>
      skir.ValueLocation(resource: resource, path: path);

  /// Where one link of it is, in [item] of the collection.
  skir.ValuePath linkIn(skir.ItemId item) => skir.ValuePath(
    segments: [
      ...path.segments,
      if (collection) skir.PathSegment.createItem(id: item),
      if (within case final name?) skir.PathSegment.createField(name: name),
    ],
  );
}

extension LinkOutletFields on AuthoringDocument {
  /// The fields of [resource] that lead to what follows it, in the order its
  /// type writes them. The link to its owner is not one of them, since that is
  /// where it lives, and neither is what its formulas name.
  List<LinkOutletField> linkOutletsOf(skir.ResourceId resource) {
    final record = this.resource(resource);
    if (record == null) return const [];
    final unlinked = {
      for (final relation in catalog.snapshot.relations)
        if (!relation.linksResources) ...[
          relation.first.id,
          relation.second.id,
        ],
    };
    ({skir.EndpointId endpoint, skir.ResourceMatch target})? at(
      skir.ValuePath path,
    ) {
      final found = catalog.referenceTypeAt(record, path);
      return found == null || unlinked.contains(found.endpoint) ? null : found;
    }

    final probe = skir.ItemId(value: "panel:outlet:probe");
    final outlets = <LinkOutletField>[];
    for (final field in catalog.fields(record.configuration)) {
      final name = field.template.key;
      if (at(editorRootPath.field(name)) case final link?) {
        outlets.add(LinkOutletField(name: name, target: link.target));
        continue;
      }
      final item = catalog.collectionItemType(field.type);
      if (item == null) continue;
      final each = LinkOutletField(
        name: name,
        target: skir.ResourceMatch.anyResource,
        collection: true,
      );
      if (at(each.linkIn(probe)) case final link?) {
        outlets.add(each.copyWith(target: link.target));
        continue;
      }
      final use = catalog.namedUse(item);
      if (use == null) continue;
      for (final part in catalog.fields(selectionOfUse(use))) {
        final link = catalog.referenceOf(part.type);
        if (link == null || unlinked.contains(link.endpoint)) continue;
        outlets.add(
          each.copyWith(
            target: link.target,
            item: item,
            within: part.template.key,
          ),
        );
        break;
      }
    }
    // The fields of a type begin with those it inherits, whatever it writes
    // first itself.
    final written = switch (catalog
        .selected(record.configuration)
        ?.definition
        .representation) {
      skir.RepresentationTemplate_recordWrapper(:final value) => [
        for (final field in value.fields) field.owner.name,
      ],
      _ => const <String>[],
    };
    return outlets.sortedBy<num>(
      (it) => switch (written.indexOf(it.name)) {
        -1 => written.length,
        final at => at,
      },
    );
  }

  /// The resources of [among] that a new link of [outlet] at [resource] can
  /// lead to without another question. Only a way that says more than where it
  /// leads can lead to the same one twice.
  Set<skir.ResourceId> outletTargets(
    skir.ResourceId resource,
    LinkOutletField outlet,
    Iterable<skir.ResourceId> among,
  ) =>
      {
        for (final id in among)
          if (id != resource)
            if (this.resource(id) case final record?
                when catalog.fits(record.configuration, outlet.target) ==
                    ResourceFit.yes)
              id,
      }.difference(
        outlet.collection && outlet.item == null
            ? linkedAt(outlet.of(resource))
            : {},
      );
}

extension GraphLinkEdits on AuthoringEdit {
  /// Lets [resource] lead to [target] through [outlet]. A single link that
  /// already leads somewhere leads to [target] from then on.
  void linkThrough(
    skir.ResourceId resource,
    LinkOutletField outlet,
    skir.ResourceId target,
  ) {
    final whole = outlet.of(resource);
    final item = outlet.item;
    if (item == null) {
      linkDropped(whole, [target]);
      return;
    }
    final id = skir.ItemId(value: "panel:link:${const Uuid().v4()}");
    final last = switch (this.resource(resource)?.readAt(outlet.path)) {
      PortablePathValue(:final value) => value.authoredItems?.lastOrNull,
      _ => null,
    };
    final inserted = insert(
      whole,
      last?.id,
      skir.ListItem(id: id, value: _newWay(item, outlet, last?.value)),
    );
    if (inserted case PortablePathUnavailable(:final message)) {
      throw StateError(message);
    }
    lead(
      skir.ValueLocation(resource: resource, path: outlet.linkIn(id)),
      target,
    );
  }

  /// An item of [type] that leads nowhere yet. What else it holds, such as its
  /// weight, starts as in [before], the way in front of it.
  skir.DataValue _newWay(
    skir.TypeUse type,
    LinkOutletField outlet,
    skir.DataValue? before,
  ) {
    final checked = catalog;
    final use = checked?.namedUse(type);
    if (checked == null || use == null) return defaultValue(type);
    return skir.DataValue.createNamed(
      actualType: use,
      payload: skir.DataValue.createRecord(
        fields: [
          for (final part in checked.fields(selectionOfUse(use)))
            skir.FieldValue(
              name: part.template.key,
              value: switch (before?.authoredField(part.template.key)) {
                final value? when part.template.key != outlet.within => value,
                _ => defaultValue(part.type),
              },
            ),
        ],
      ),
    );
  }

  /// Lets the one link at [link] lead to [target], and keeps what else the item
  /// around it holds.
  void lead(skir.ValueLocation link, skir.ResourceId target) {
    final checked =
        catalog ?? (throw StateError("The editor catalog is unavailable"));
    final choice =
        automaticLink(this, checked, link, target) ??
        (throw StateError("The resource cannot be linked here"));
    applyResolvedReference(
      resolveReference(
        catalog: checked,
        plan: choice.plan,
        target: choice.target,
      ),
    );
  }

  /// Moves [resource] to the free place nearest to [at], in grid units, among
  /// the others of its page.
  void placeNear(skir.ResourceId resource, Offset at) {
    final checked =
        catalog ?? (throw StateError("The editor catalog is unavailable"));
    final own = this.resource(resource)?.graphRect(checked);
    if (own == null) return;
    final relations = toDocument().relations;
    final siblings = switch (relations.ownerOf(resource)) {
      final owner? => relations.ownedBy(owner),
      null => const <skir.ResourceId>[],
    };
    final place = const GraphIncrementalPlacer()
        .placeGroup(
          obstacles: [
            for (final id in siblings)
              if (id != resource) ?this.resource(id)?.graphRect(checked),
          ],
          group: [own],
          anchor: at,
        )
        .single;
    moveGraphPlacement(resource, place.x, place.y);
  }
}
