import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

extension OwningFields on AuthoringDocument {
  /// The field of [owner] that can hold [resource] as its own, whoever owns
  /// that now. Null without one, and when more than one could be meant.
  skir.ValueLocation? owningField(
    skir.ResourceId owner,
    skir.ResourceId resource,
  ) {
    final record = this.resource(owner);
    if (record == null) return null;
    final owning = {
      for (final relation in catalog.snapshot.relations)
        if (relation.ownsResources)
          if (relation.first.cardinality == skir.EndpointCardinality.one)
            relation.first.id
          else
            relation.second.id,
    };
    final fields = {
      for (final found in catalog.referenceCollections(record))
        if (owning.contains(found.endpoint))
          skir.ValueLocation(resource: owner, path: found.path),
    };
    return fields.where((field) {
      final probe = field.item(skir.ItemId(value: "panel:owner:probe"));
      return automaticLink(this, catalog, probe, resource) != null;
    }).singleOrNull;
  }
}

extension OwnerEdits on AuthoringEdit {
  /// Takes [resource] from its owner and gives it to [owner].
  void giveTo(skir.ResourceId owner, skir.ResourceId resource) {
    final document = toDocument();
    final field =
        document.owningField(owner, resource) ??
        (throw StateError("This cannot go in there"));
    captureResourceOperationInvocation(
      document: document,
      targets: [resource],
    ).origin.occurrences.forEach(disconnect);
    linkDropped(field, [resource]);
  }
}
