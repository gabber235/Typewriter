import "package:typewriter_panel/infrastructure/protocols/skir/skir.dart"
    as skir;
import "package:typewriter_panel/typewriter_panel.dart";

// The ids mirror the interfaces with these names in
// services/sdk/typewriter-api/src/main/kotlin/com/typewritermc/authoring. The
// catalog publishes which types declare them, but not what that means.
final carrierTypeRef = _contract("Carrier");
final authoringOnlyTypeRef = _contract("AuthoringOnly");

skir.TypeDefinitionId _contract(String name) => skir.TypeDefinitionId(
  typeId: skir.TypeId.createQualified(
    namespace: "kotlin",
    name: "com.typewritermc.authoring.$name",
  ),
  revision: 1,
);

extension AnnotationCapabilities on CheckedEditorCatalog {
  /// Whether what lies on a [type] goes along with it.
  bool carries(skir.TypeSelection type) =>
      nominalDefinitions(type).contains(carrierTypeRef);

  /// Whether a [type] is only there for the people who author.
  bool isAuthoringOnly(skir.TypeSelection type) =>
      nominalDefinitions(type).contains(authoringOnlyTypeRef);
}

extension GraphSurroundings on AuthoringDocument {
  /// [resources], then everything that lies on the ones among them that carry.
  List<skir.ResourceId> withLoad(Iterable<skir.ResourceId> resources) {
    final load = [
      for (final graph in resources.map(relations.ownerOf).nonNulls.toSet())
        ...GraphCarriers([
          for (final id in relations.children[graph] ?? const <Never>[])
            if (resource(id) case final record?)
              if (record.graphRect(catalog) case final place?)
                GraphElement(
                  id: GraphIdentifier(id.value),
                  x: place.x,
                  y: place.y,
                  width: place.width,
                  height: place.height,
                  carries: catalog.carries(record.configuration),
                  builder: (_) => const SizedBox.shrink(),
                ),
        ]).withLoad({for (final id in resources) GraphIdentifier(id.value)}),
    ];
    return {
      ...resources,
      for (final id in load) skir.ResourceId(value: id.id),
    }.toList();
  }

  /// What to create to have something around [resources] that carries them, or
  /// null when they do not stand together on one graph or nothing on it can.
  CreationAim? groundAround(Iterable<skir.ResourceId> resources) {
    final page = resources.map(relations.ownerOf).toSet().singleOrNull;
    final owner = page == null ? null : resource(page);
    final places = [
      for (final id in resources) resource(id)?.graphRect(catalog),
    ];
    final around = places.nonNulls.graphBounds;
    if (page == null ||
        owner == null ||
        around == null ||
        places.contains(null)) {
      return null;
    }
    for (final field in catalog.owningFields(owner.configuration)) {
      final member = field.memberType;
      final aim = CreationAim(
        type: carrierTypeRef,
        owner: skir.ValueLocation(resource: page, path: field.path),
        fits: (choice) =>
            (member == null ||
                catalog
                    .nominalDefinitions(choice.configuration)
                    .contains(member)) &&
            catalog.canOwn(
              owner.configuration,
              field.ownership,
              choice.configuration,
            ),
        also: (edit, created) => edit
          ..moveGraphPlacement(created, around.x - _margin, around.y - _margin)
          ..resizeGraphPlacement(
            created,
            around.width + 2 * _margin,
            around.height + 2 * _margin,
          ),
      );
      if (aim.choices(catalog).isNotEmpty) return aim;
    }
    return null;
  }

  /// The cells between what lies on it and its edge, where its title fits.
  static const _margin = 1;
}
