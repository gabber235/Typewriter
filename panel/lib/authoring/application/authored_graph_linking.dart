import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

part "authored_graph_linking.freezed.dart";

/// A field of a resource from which links leave: a link, or a collection whose
/// [items] each hold one.
@freezed
abstract class LinkOutletField with _$LinkOutletField {
  const factory LinkOutletField({
    required String name,
    required skir.ResourceMatch target,

    /// How the items of a collection hold their link.
    LinkItems? items,

    /// Whether its links have weights to choose between them.
    @Default(false) bool weighs,
  }) = _LinkOutletField;

  const LinkOutletField._();

  bool get collection => items != null;

  skir.ValuePath get path => editorRootPath.field(name);

  /// Where it is on [resource].
  skir.ValueLocation of(skir.ResourceId resource) =>
      skir.ValueLocation(resource: resource, path: path);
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
      final collection = skir.ValueLocation(
        resource: resource,
        path: editorRootPath.field(name),
      );
      final items = linkItemsAt(collection);
      if (items == null) continue;
      final link = switch (items.record) {
        null => at(items.linkIn(collection, probe).path),
        final type => switch (catalog.referenceOf(
          catalog.valueTypeAt(type, items.link),
        )) {
          final found? when !unlinked.contains(found.endpoint) => found,
          _ => null,
        },
      };
      if (link == null) continue;
      outlets.add(
        LinkOutletField(
          name: name,
          target: link.target,
          items: items,
          weighs: switch (items.record) {
            final type? =>
              catalog.fields(type).any((it) => it.template.key == "weight"),
            null => false,
          },
        ),
      );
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
        outlet.collection && outlet.items?.record == null
            ? linkedAt(outlet.of(resource))
            : {},
      );
}

extension WhatFollows on AuthoringDocument {
  /// What a person can create for a new link of [outlet], owned by [owner].
  /// Null when nothing new can stand there.
  CreationAim? whatFollows(
    LinkOutletField outlet, {
    required skir.ValueLocation owner,
    required void Function(AuthoringEdit edit, skir.ResourceId created) also,
  }) {
    final type = switch (outlet.target) {
      skir.ResourceMatch_definitionWrapper(:final value) => value,
      skir.ResourceMatch_typeWrapper(:final value) => value.definition,
      _ => null,
    };
    if (type == null) return null;
    final holder = resource(owner.resource);
    final member = holder == null
        ? null
        : catalog.owningFieldAt(holder.configuration, owner.path)?.memberType;
    final aim = CreationAim(
      type: type,
      owner: owner,
      fits: (choice) =>
          (member == null ||
              catalog
                  .nominalDefinitions(choice.configuration)
                  .contains(member)) &&
          catalog.fits(choice.configuration, outlet.target) != ResourceFit.no,
      also: also,
    );
    return aim.choices(catalog).isEmpty ? null : aim;
  }
}

extension GraphLinkEdits on AuthoringEdit {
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

  /// Moves [resource] to the free place that reads as coming after [before],
  /// where both have a place.
  void placeAfter(skir.ResourceId resource, skir.ResourceId before) {
    final checked =
        catalog ?? (throw StateError("The editor catalog is unavailable"));
    final from = this.resource(before)?.graphRect(checked);
    final own = this.resource(resource)?.graphRect(checked);
    if (from == null || own == null) return;
    placeNear(
      resource,
      Offset(from.right + _between + own.width / 2, from.center.dy),
    );
  }

  /// The room for a line between two cards, in grid units.
  static const _between = 2;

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
          obstacles: obstaclesFor([resource], among: siblings),
          group: [own],
          anchor: at,
        )
        .single;
    moveGraphPlacement(resource, place.x, place.y);
  }
}
